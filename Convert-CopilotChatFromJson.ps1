<#
.SYNOPSIS
    Convert an existing Copilot chat JSON file to markdown format

.DESCRIPTION
    This script takes an existing JSON chat export file and converts it to 
    beautiful markdown format using the same conversion functionality as 
    Save-CopilotChat.ps1. The output is saved in the organized sessions/YYYY-MM/ 
    structure with auto-generated topic from chat content.

.PARAMETER JsonFilePath
    Path to the existing JSON chat export file to convert

.PARAMETER OutputTopic
    Optional custom topic for the output filename. If not provided, 
    topic will be auto-generated from chat content

.EXAMPLE
    .\Convert-CopilotChatFromJson.ps1 -JsonFilePath "C:\Downloads\chat-export.json"
    # Convert with auto-generated topic

.EXAMPLE
    .\Convert-CopilotChatFromJson.ps1 -JsonFilePath "chat.json" -OutputTopic "azure-deployment"
    # Convert with custom topic

.NOTES
    Author: Zachary Luz
    Version: 1.0.0
    Release Date: January 2026
    
    Requires: Python 3.6+
    Auto-downloads: https://github.com/peckjon/copilot-chat-to-markdown

    This script uses the same conversion engine as Save-CopilotChat.ps1
    but works with existing JSON files instead of triggering VS Code exports.
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$JsonFilePath,
    
    [string]$OutputTopic = ""
)

$ErrorActionPreference = "Stop"

# ============================================================================
# CONFIGURATION - Matching the main Save-CopilotChat.ps1 configuration
# ============================================================================
$Config = @{
    # Output settings
    SessionsFolderName   = "sessions"
    DateFormat           = "yyyy-MM-dd"
    YearMonthFormat      = "yyyy-MM"
    TimestampFormat      = "HHmmss"
    TopicMaxLength       = 50

    # Converter settings
    ConverterFileName    = "chat_to_markdown.py"
    ConverterUrl         = "https://raw.githubusercontent.com/peckjon/copilot-chat-to-markdown/main/chat_to_markdown.py"
}

Write-Host "`n🔄 Copilot Chat JSON to Markdown Converter" -ForegroundColor Cyan
Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
Write-Host ""

# ============================================================================
# STEP 1: Validate Input File
# ============================================================================
# Convert to absolute path if relative
$JsonFilePath = Resolve-Path $JsonFilePath -ErrorAction Stop

if (-not (Test-Path $JsonFilePath)) {
    Write-Host "❌ JSON file not found: $JsonFilePath" -ForegroundColor Red
    exit 1
}

Write-Host "✓ Input file: " -ForegroundColor Green -NoNewline
Write-Host (Split-Path $JsonFilePath -Leaf) -ForegroundColor Cyan
Write-Host "  Location: $(Split-Path $JsonFilePath -Parent)" -ForegroundColor Gray
Write-Host ""

# ============================================================================
# STEP 2: Determine Topic
# ============================================================================
$autoGenerateTopic = [string]::IsNullOrWhiteSpace($OutputTopic)

if ($autoGenerateTopic) {
    Write-Host "🤖 Generating topic from chat content..." -ForegroundColor Cyan
    try {
        $chatData = Get-Content $JsonFilePath -Raw | ConvertFrom-Json

        # Get first user message - extract actual text from message structure
        $firstMessage = ""
        if ($chatData.requests -and $chatData.requests.Count -gt 0) {
            $messageObj = $chatData.requests[0].message

            # Try different message structures:
            # 1. Direct .text property (most common)
            if ($messageObj.text -and $messageObj.text -is [string]) {
                $firstMessage = $messageObj.text
            }
            # 2. Array of parts with .value
            elseif ($messageObj -is [Array] -and $messageObj.Count -gt 0) {
                foreach ($part in $messageObj) {
                    if ($part.value -and $part.value -is [string]) {
                        $firstMessage = $part.value
                        break
                    }
                    elseif ($part.text -and $part.text -is [string]) {
                        $firstMessage = $part.text
                        break
                    }
                }
            }
            # 3. Direct .value property
            elseif ($messageObj.value) {
                $firstMessage = $messageObj.value
            }
            
            # Fallback if no message found
            if ([string]::IsNullOrWhiteSpace($firstMessage)) {
                $firstMessage = "chat-session"
            }

            # Clean and truncate for filename
            $generatedTopic = $firstMessage -replace '[\\\/:*?"<>|]', '' -replace '\s+', '-' -replace '[^\w-]', ''
            $generatedTopic = $generatedTopic.ToLower().Trim('-')

            # Limit to configured maximum length
            if ($generatedTopic.Length -gt $Config.TopicMaxLength) {
                $generatedTopic = $generatedTopic.Substring(0, $Config.TopicMaxLength).TrimEnd('-')
            }

            $safeTopic = $generatedTopic
            Write-Host "✓ Generated topic: " -ForegroundColor Green -NoNewline
            Write-Host $safeTopic -ForegroundColor Cyan
        }
    }
    catch {
        Write-Host "⚠ Could not parse chat - using timestamp" -ForegroundColor Yellow
        $safeTopic = "chat-$(Get-Date -Format $Config.DateFormat)-$(Get-Date -Format $Config.TimestampFormat)"
    }
}
else {
    # Sanitize provided topic for filename
    $safeTopic = $OutputTopic -replace '[\\\/:*?"<>|]', '-' -replace '\s+', '-' -replace '-+', '-'
    $safeTopic = $safeTopic.ToLower().Trim('-')
    Write-Host "✓ Using provided topic: " -ForegroundColor Green -NoNewline
    Write-Host $safeTopic -ForegroundColor Cyan
}

Write-Host ""

# ============================================================================
# STEP 3: Setup Output Paths
# ============================================================================
$scriptDir = $PSScriptRoot
$date = Get-Date -Format $Config.DateFormat
$yearMonth = Get-Date -Format $Config.YearMonthFormat
$timestamp = Get-Date -Format $Config.TimestampFormat
$filename = "${date}_${timestamp}_${safeTopic}.md"

$sessionsDir = Join-Path $scriptDir "$($Config.SessionsFolderName)\$yearMonth"
$converterScript = Join-Path $scriptDir $Config.ConverterFileName
$outputPath = Join-Path $sessionsDir $filename

# Create sessions directory
if (-not (Test-Path $sessionsDir)) {
    New-Item -ItemType Directory -Path $sessionsDir -Force | Out-Null
    Write-Host "✓ Created: sessions\$yearMonth\" -ForegroundColor Green
    Write-Host ""
}

Write-Host "📁 Output will be saved to:" -ForegroundColor Yellow
Write-Host "   $outputPath" -ForegroundColor Cyan
Write-Host ""

# ============================================================================
# STEP 4: Check Python
# ============================================================================
try {
    $pythonVersion = python --version 2>&1
    Write-Host "✓ Python found: $pythonVersion" -ForegroundColor Green
}
catch {
    Write-Host "❌ Python not found. Install Python 3.6+ first." -ForegroundColor Red
    Write-Host "   Download from: https://www.python.org/downloads/" -ForegroundColor Yellow
    exit 1
}

# ============================================================================
# STEP 5: Download Converter (if needed)
# ============================================================================
if (-not (Test-Path $converterScript)) {
    Write-Host "📥 Downloading $($Config.ConverterFileName)..." -ForegroundColor Yellow

    try {
        Invoke-WebRequest -Uri $Config.ConverterUrl -OutFile $converterScript
        Write-Host "✓ Downloaded converter script" -ForegroundColor Green
    }
    catch {
        Write-Host "❌ Failed to download converter: $_" -ForegroundColor Red
        exit 1
    }
}
else {
    Write-Host "✓ Converter script found" -ForegroundColor Green
}
Write-Host ""

# ============================================================================
# STEP 6: Convert JSON to Markdown
# ============================================================================
Write-Host "🔄 Converting JSON to markdown..." -ForegroundColor Cyan

try {
    python $converterScript $JsonFilePath $outputPath

    if (Test-Path $outputPath) {
        $fileSize = [math]::Round((Get-Item $outputPath).Length / 1KB, 2)
        Write-Host ""
        Write-Host "✅ Chat converted successfully!" -ForegroundColor Green
        Write-Host ""
        Write-Host "📁 Location: $outputPath" -ForegroundColor Cyan
        Write-Host "📏 Size: $fileSize KB" -ForegroundColor Gray
        Write-Host ""

        # Ask to open
        $open = Read-Host "Open file in VS Code? (y/n)"
        if ($open -eq 'y') {
            code $outputPath
        }

        Write-Host ""
        Write-Host "🎉 Done! Chat saved to sessions\$yearMonth\" -ForegroundColor Green

    }
    else {
        Write-Host "❌ Conversion failed - output file not created" -ForegroundColor Red
        exit 1
    }

}
catch {
    Write-Host "❌ Conversion error: $_" -ForegroundColor Red
    Write-Host ""
    Write-Host "Troubleshooting:" -ForegroundColor Yellow
    Write-Host "1. Verify JSON is valid: python -c `"import json; json.load(open('$JsonFilePath'))`"" -ForegroundColor Gray
    Write-Host "2. Check Python version: python --version (need 3.6+)" -ForegroundColor Gray
    Write-Host "3. Try manually: python $converterScript `"$JsonFilePath`" `"$outputPath`"" -ForegroundColor Gray
    exit 1
}