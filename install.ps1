# =============================================================================
#  irm - Free AI Chat Installer
#  Установщик: собирает API-ключи бесплатных ИИ, создаёт .env и запускает чат
#  Запуск: irm <URL> | iex
# =============================================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# ---- Конфигурация ----
$IrmDir = Join-Path $env:USERPROFILE '.irm'
$EnvFile = Join-Path $IrmDir '.env'
$ChatScript = Join-Path $IrmDir 'irm.ps1'

# Сервисы ИИ: имя, переменная ключа, URL регистрации, описание
$services = @(
    @{
        Name        = 'OpenRouter'
        EnvKey      = 'OPENROUTER_API_KEY'
        SignupUrl   = 'https://openrouter.ai/'
        Description = 'Доступ к сотням моделей, включая бесплатные (:free)'
    },
    @{
        Name        = 'DeepSeek'
        EnvKey      = 'DEEPSEEK_API_KEY'
        SignupUrl   = 'https://platform.deepseek.com/'
        Description = 'DeepSeek V3 / R1 - отличные бесплатные модели для кода'
    },
    @{
        Name        = 'Groq'
        EnvKey      = 'GROQ_API_KEY'
        SignupUrl   = 'https://console.groq.com/'
        Description = 'Бесплатный tier с быстрыми моделями Llama'
    },
    @{
        Name        = 'Google Gemini'
        EnvKey      = 'GEMINI_API_KEY'
        SignupUrl   = 'https://aistudio.google.com/app/apikey'
        Description = 'Бесплатный tier Gemini Flash'
    },
    @{
        Name        = 'Mistral'
        EnvKey      = 'MISTRAL_API_KEY'
        SignupUrl   = 'https://console.mistral.ai/'
        Description = 'Бесплатный tier Mistral Small'
    },
    @{
        Name        = 'Hugging Face'
        EnvKey      = 'HF_API_KEY'
        SignupUrl   = 'https://huggingface.co/settings/tokens'
        Description = 'Бесплатный Inference API для open-weight моделей'
    }
)

# ---- Вспомогательные функции ----
function Write-Logo {
    Write-Host ""
    Write-Host "  ██╗██████╗ ███╗   ███╗" -ForegroundColor Cyan
    Write-Host "  ██║██╔══██╗████╗ ████║" -ForegroundColor Cyan
    Write-Host "  ██║██████╔╝██╔████╔██║" -ForegroundColor Cyan
    Write-Host "  ██║██╔══██╗██║╚██╔╝██║" -ForegroundColor Cyan
    Write-Host "  ██║██║  ██║██║ ╚═╝ ██║" -ForegroundColor Cyan
    Write-Host "  ╚═╝╚═╝  ╚═╝╚═╝     ╚═╝" -ForegroundColor Cyan
    Write-Host "  Бесплатный мульти-ИИ чат для кода" -ForegroundColor Green
    Write-Host "  ==================================" -ForegroundColor DarkGray
    Write-Host ""
}

function Test-Key {
    param([string]$Service, [string]$Key)
    # Простая проверка: ключ не пустой и имеет разумную длину
    return ($Key.Length -ge 20)
}

# ---- Основная логика ----
try {
    Write-Logo
    Write-Host "  Установка irm в: $IrmDir" -ForegroundColor Yellow
    Write-Host ""

    # 1. Создаём директорию
    if (-not (Test-Path $IrmDir)) {
        New-Item -ItemType Directory -Path $IrmDir -Force | Out-Null
    }

    # 2. Собираем ключи
    Write-Host "  [1/3] Сбор API-ключей бесплатных ИИ..." -ForegroundColor Cyan
    Write-Host "  (можно пропустить любой сервис, нажав Enter)" -ForegroundColor DarkGray
    Write-Host ""

    $envLines = @()
    $envLines += "# irm - Free AI Chat configuration"
    $envLines += "# Created: $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
    $envLines += ""

    foreach ($svc in $services) {
        Write-Host "  --- $($svc.Name) ---" -ForegroundColor Magenta
        Write-Host "  $($svc.Description)" -ForegroundColor DarkGray
        Write-Host "  Получить ключ: $($svc.SignupUrl)" -ForegroundColor DarkGray

        $existing = ''
        if (Test-Path $EnvFile) {
            $line = (Get-Content $EnvFile | Where-Object { $_ -like "$($svc.EnvKey)=*" } | Select-Object -First 1)
            if ($line) { $existing = $line.Split('=', 2)[1].Trim() }
        }

        $prompt = "  Вставьте ключ $($svc.Name) (Enter = пропустить)"
        if ($existing) { $prompt += " [оставлено: $($existing.Substring(0, [Math]::Min(8, $existing.Length)))...]" }
        $key = Read-Host -Prompt $prompt

        if (-not $key -and $existing) { $key = $existing }

        if ($key) {
            $key = $key.Trim()
            if (Test-Key -Service $svc.Name -Key $key) {
                $envLines += "$($svc.EnvKey)=$key"
                Write-Host "  ✓ Ключ $($svc.Name) сохранён" -ForegroundColor Green
            } else {
                Write-Host "  ⚠ Ключ выглядит слишком коротким, пропускаю" -ForegroundColor Yellow
            }
        } else {
            Write-Host "  - Пропущено" -ForegroundColor DarkGray
        }
        Write-Host ""
    }

    # 3. Сохраняем .env
    Write-Host "  [2/3] Сохранение конфигурации..." -ForegroundColor Cyan
    $envLines | Set-Content -Path $EnvFile -Encoding UTF8
    Write-Host "  ✓ Конфигурация сохранена в $EnvFile" -ForegroundColor Green

    # 4. Скачиваем чат-скрипт
    Write-Host "  [3/3] Загрузка чат-клиента..." -ForegroundColor Cyan
    $chatUrl = "https://raw.githubusercontent.com/user16742/irm/main/irm.ps1"
    try {
        Invoke-WebRequest -Uri $chatUrl -OutFile $ChatScript -UseBasicParsing
        Write-Host "  ✓ Чат-клиент установлен" -ForegroundColor Green
    } catch {
        Write-Host "  ⚠ Не удалось скачать чат-клиент из $chatUrl" -ForegroundColor Yellow
        Write-Host "  Убедитесь, что репозиторий опубликован, или запустите irm.ps1 вручную" -ForegroundColor Yellow
    }
    Write-Host ""

    # 5. Запуск
    Write-Host "  Готово!" -ForegroundColor Green
    Write-Host "  Запустить чат? (Y/N)" -ForegroundColor Cyan
    $run = Read-Host
    if ($run -match '^[YyДд]') {
        if (Test-Path $ChatScript) {
            & $ChatScript
        } else {
            Write-Host "  Чат-скрипт не найден: $ChatScript" -ForegroundColor Red
        }
    } else {
        Write-Host "  Для запуска выполните: & $ChatScript" -ForegroundColor Yellow
    }

} catch {
    Write-Host "  Произошла ошибка: $_" -ForegroundColor Red
    exit 1
}