# =============================================================================
#  irm.ps1 - Free AI Chat Client
#  Мульти-ИИ чат для кода: автоматически переключается между бесплатными моделями
#  когда заканчиваются токены/запросы. Панель статуса с прогресс-барами.
# =============================================================================
param(
    [string]$ConfigPath = ""
)

# ---- Инициализация ----
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$IrmDir = Join-Path $env:USERPROFILE '.irm'
if ($ConfigPath) {
    $EnvFile = $ConfigPath
} else {
    $EnvFile = Join-Path $IrmDir '.env'
}
$StateFile = Join-Path $IrmDir '.irm_state'

# ---- Хелперы для .env ----
function Get-EnvValue {
    param([string]$File, [string]$Key)
    if (-not (Test-Path $File)) { return '' }
    $line = Get-Content $File -Encoding UTF8 | Where-Object { $_ -match "^$([regex]::Escape($Key))=" } | Select-Object -First 1
    if ($line) { return ($line -split '=', 2)[1].Trim() }
    return ''
}

# ---- Провайдеры (OpenAI-совместимые API) ----
$providers = @{
    'openrouter'  = @{ BaseUrl = 'https://openrouter.ai/api/v1';        EnvKey = 'OPENROUTER_API_KEY' }
    'deepseek'    = @{ BaseUrl = 'https://api.deepseek.com';            EnvKey = 'DEEPSEEK_API_KEY' }
    'groq'        = @{ BaseUrl = 'https://api.groq.com/openai/v1';      EnvKey = 'GROQ_API_KEY' }
    'gemini'      = @{ BaseUrl = 'https://generativelanguage.googleapis.com/v1beta/openai'; EnvKey = 'GEMINI_API_KEY' }
    'mistral'     = @{ BaseUrl = 'https://api.mistral.ai/v1';           EnvKey = 'MISTRAL_API_KEY' }
    'huggingface' = @{ BaseUrl = 'https://router.huggingface.co/v1';    EnvKey = 'HF_API_KEY' }
}

# ---- Реестр моделей: отсортированы по умению писать код (лучшие первыми) ----
$models = @(
    @{ Name = 'DeepSeek R1';              Provider = 'deepseek';    ModelId = 'deepseek-reasoner';                 Coding = 75;  Tokens = 200000; Requests = 1000 },
    @{ Name = 'Gemini 2.5 Flash';         Provider = 'gemini';      ModelId = 'gemini-2.5-flash';                  Coding = 72;  Tokens = 1000000; Requests = 1500 },
    @{ Name = 'DeepSeek V3 Chat';         Provider = 'deepseek';    ModelId = 'deepseek-chat';                     Coding = 70;  Tokens = 200000; Requests = 1000 },
    @{ Name = 'OpenRouter Free Router';   Provider = 'openrouter';  ModelId = 'openrouter/free';                   Coding = 70;  Tokens = 100000; Requests = 50 },
    @{ Name = 'Gemini 2.0 Flash';         Provider = 'gemini';      ModelId = 'gemini-2.0-flash';                  Coding = 68;  Tokens = 1000000; Requests = 1500 },
    @{ Name = 'Groq Llama 3.3 70B';       Provider = 'groq';        ModelId = 'llama-3.3-70b-versatile';           Coding = 65;  Tokens = 1000000; Requests = 14400 },
    @{ Name = 'HF Llama 3.3 70B';         Provider = 'huggingface'; ModelId = 'meta-llama/llama-3.3-70b-instruct'; Coding = 63;  Tokens = 100000; Requests = 2000 },
    @{ Name = 'Groq QwQ 32B';             Provider = 'groq';        ModelId = 'qwen-qwq-32b';                     Coding = 60;  Tokens = 1000000; Requests = 14400 },
    @{ Name = 'Mistral Small';            Provider = 'mistral';     ModelId = 'mistral-small-latest';              Coding = 55;  Tokens = 500000; Requests = 5000 },
    @{ Name = 'NVIDIA Nemotron 3 Ultra';  Provider = 'openrouter';  ModelId = 'nvidia/nemotron-3-ultra-550b-a55b:free'; Coding = 49; Tokens = 50000; Requests = 50 },
    @{ Name = 'Groq Llama 3.1 8B';        Provider = 'groq';        ModelId = 'llama-3.1-8b-instant';              Coding = 45;  Tokens = 1000000; Requests = 14400 },
    @{ Name = 'Gemma 4 31B';              Provider = 'openrouter';  ModelId = 'google/gemma-4-31b-it:free';         Coding = 43;  Tokens = 50000; Requests = 50 },
    @{ Name = 'Gemma 4 26B';              Provider = 'openrouter';  ModelId = 'google/gemma-4-26b-a4b-it:free';     Coding = 39;  Tokens = 50000; Requests = 50 },
    @{ Name = 'NVIDIA Nemotron 3 Super';  Provider = 'openrouter';  ModelId = 'nvidia/nemotron-3-super-120b-a12b:free'; Coding = 38; Tokens = 50000; Requests = 50 },
    @{ Name = 'Cohere North Mini Code';   Provider = 'openrouter';  ModelId = 'cohere/north-mini-code:free';        Coding = 37;  Tokens = 50000; Requests = 50 },
    @{ Name = 'Nemotron 3.5 Lightning';   Provider = 'openrouter';  ModelId = 'nvidia/nemotron-3.5-lightning:free'; Coding = 27;  Tokens = 50000; Requests = 50 },
    @{ Name = 'Ling 3.0 Tiny';            Provider = 'openrouter';  ModelId = 'inclusionai/ling-3.0-tiny:free';     Coding = 27;  Tokens = 50000; Requests = 50 },
    @{ Name = 'gpt-oss-20b';              Provider = 'openrouter';  ModelId = 'openai/gpt-oss-20b:free';            Coding = 21;  Tokens = 50000; Requests = 50 }
)

# ---- Состояние использования (счётчики токенов/запросов) ----
$state = @{}
function Load-State {
    $state.Clear()
    if (Test-Path $StateFile) {
        Get-Content $StateFile -Encoding UTF8 | ForEach-Object {
            if ($_ -match '^([^=]+)=(.*)$') { $state[$matches[1].Trim()] = $matches[2].Trim() }
        }
    }
}
function Save-State {
    $lines = $state.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }
    $lines | Set-Content -Path $StateFile -Encoding UTF8
}
function Get-Counter {
    param([string]$ModelId, [string]$Type)
    $key = "IRM_${Type}_" + ($ModelId -replace '[^a-zA-Z0-9]', '_')
    if ($state.ContainsKey($key)) { return [long]$state[$key] }
    return 0
}
function Add-Counter {
    param([string]$ModelId, [string]$Type, [long]$Delta)
    $key = "IRM_${Type}_" + ($ModelId -replace '[^a-zA-Z0-9]', '_')
    $cur = Get-Counter -ModelId $ModelId -Type $Type
    $state[$key] = ($cur + $Delta).ToString()
    Save-State
}

# ---- Прогресс-бар ----
function Get-Bar {
    param([double]$Percent, [int]$Width = 18)
    if ($Percent -lt 0) { $Percent = 0 }
    if ($Percent -gt 100) { $Percent = 100 }
    $filled = [Math]::Floor($Percent / 100 * $Width)
    $bar = ('#' * $filled) + ('-' * ($Width - $filled))
    return $bar
}

# ---- Проверка доступности моделей ----
function Get-AvailableModels {
    $result = @()
    foreach ($m in $models) {
        $prov = $providers[$m.Provider]
        $key = Get-EnvValue -File $EnvFile -Key $prov.EnvKey
        if (-not $key) { continue }
        # Проверяем не исчерпан ли лимит
        $usedT = Get-Counter -ModelId $m.ModelId -Type 'TOK'
        $usedR = Get-Counter -ModelId $m.ModelId -Type 'REQ'
        if ($usedT -lt $m.Tokens -and $usedR -lt $m.Requests) {
            $result += $m
        }
    }
    return $result
}

# ---- Отправка запроса ----
function Invoke-ChatRequest {
    param($Model, [object[]]$Messages)

    $prov = $providers[$Model.Provider]
    $key = Get-EnvValue -File $EnvFile -Key $prov.EnvKey
    if (-not $key) { throw "Нет ключа для провайдера $($Model.Provider)" }

    $uri = "$($prov.BaseUrl)/chat/completions"
    $body = @{
        model    = $Model.ModelId
        messages = $Messages
        max_tokens = [Math]::Min(4096, [int]($Model.Tokens * 0.2))
    } | ConvertTo-Json -Depth 8

    $headers = @{ 'Authorization' = "Bearer $key" }
    if ($Model.Provider -eq 'openrouter') {
        $headers['HTTP-Referer'] = 'https://github.com/user16742/irm'
        $headers['X-Title'] = 'irm free AI chat'
    }

    try {
        $resp = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -Body $body -ContentType 'application/json'
        return $resp
    } catch {
        $statusCode = $null
        if ($_.Exception.Response) { $statusCode = [int]$_.Exception.Response.StatusCode }
        if ($statusCode -eq 429 -or $statusCode -eq 401 -or $statusCode -eq 402 -or $statusCode -eq 403) {
            # Исчерпан лимит / нет доступа — помечаем модель как израсходованную
            Add-Counter -ModelId $Model.ModelId -Type 'REQ' -Delta $Model.Requests
            throw "LIMIT"
        }
        throw
    }
}

# ---- Панель статуса с прогресс-барами ----
function Show-Status {
    param($Current, [object[]]$Available)

    $total = $models.Count
    $left = $Available.Count
    $pct = if ($total -gt 0) { [Math]::Round($left / $total * 100) } else { 0 }

    if ($Current) {
        $usedT = Get-Counter -ModelId $Current.ModelId -Type 'TOK'
        $usedR = Get-Counter -ModelId $Current.ModelId -Type 'REQ'
        $remT = [Math]::Max(0, $Current.Tokens - $usedT)
        $remR = [Math]::Max(0, $Current.Requests - $usedR)
        $pT = if ($Current.Tokens -gt 0) { [Math]::Round($remT / $Current.Tokens * 100) } else { 0 }
        $pR = if ($Current.Requests -gt 0) { [Math]::Round($remR / $Current.Requests * 100) } else { 0 }

        Write-Host ""
        Write-Host ("┌─ irm · текущая модель: {0}  (кодинг: {1})" -f $Current.Name, $Current.Coding) -ForegroundColor Cyan
        Write-Host ("│  Токены  [{0}] {1,6:N0} / {2,7:N0}  ({3}%)" -f (Get-Bar $pT), $remT, $Current.Tokens, $pT) -ForegroundColor Green
        Write-Host ("│  Запросы [{0}] {1,6:N0} / {2,7:N0}  ({3}%)" -f (Get-Bar $pR), $remR, $Current.Requests, $pR) -ForegroundColor Yellow
        Write-Host ("│  Модели  [{0}] {1,3} из {2} ещё доступны" -f (Get-Bar $pct), $left, $total) -ForegroundColor Magenta
        Write-Host "└────────────────────────────────────────────────────" -ForegroundColor DarkGray
    } else {
        Write-Host "⚠ Нет доступных моделей. Проверьте ключи в .env" -ForegroundColor Red
    }
}

# ---- Логотип ----
function Write-Logo {
    Write-Host ""
    Write-Host ("  ██╗██████╗ ███╗   ███╗") -ForegroundColor Cyan
    Write-Host ("  ██║██╔══██╗████╗ ████║") -ForegroundColor Cyan
    Write-Host ("  ██║██████╔╝██╔████╔██║") -ForegroundColor Cyan
    Write-Host ("  ██║██╔══██╗██║╚██╔╝██║") -ForegroundColor Cyan
    Write-Host ("  ██║██║  ██║██║ ╚═╝ ██║") -ForegroundColor Cyan
    Write-Host ("  ╚═╝╚═╝  ╚═╝╚═╝     ╚═╝") -ForegroundColor Cyan
    Write-Host ("  Бесплатный мульти-ИИ чат для кода") -ForegroundColor Green
    Write-Host ("  Переключение моделей — автоматически при исчерпании лимита") -ForegroundColor DarkGray
    Write-Host ("  Введите 'exit' или 'quit' для выхода") -ForegroundColor DarkGray
    Write-Host ""
}

# =============================================================================
#  ОСНОВНОЙ ЦИКЛ
# =============================================================================
try {
    Load-State

    if (-not (Test-Path $EnvFile)) {
        Write-Host "Файл .env не найден: $EnvFile" -ForegroundColor Red
        Write-Host "Сначала запустите установщик: irm <URL> | iex" -ForegroundColor Yellow
        exit 1
    }

    Write-Logo

    # Доступные модели (отсортированы по кодингу, лучшие первыми)
    $available = @(Get-AvailableModels)
    if ($available.Count -eq 0) {
        Show-Status -Current $null -Available @()
        Write-Host "Добавьте ключи в $EnvFile и перезапустите." -ForegroundColor Yellow
        exit 1
    }

    $currentIndex = 0
    $current = $available[$currentIndex]

    Show-Status -Current $current -Available $available
    Write-Host "Начинаем с: $($current.Name) ($($current.ModelId))" -ForegroundColor Green
    Write-Host ""

    # История диалога
    $messages = @(
        @{ role = 'system'; content = 'Ты — полезный ассистент для написания кода. Отвечай кратко, приводи готовый код, объясняй только важное.' }
        )

    while ($true) {
        # Проверка лимита текущей модели перед запросом
        $usedT = Get-Counter -ModelId $current.ModelId -Type 'TOK'
        $usedR = Get-Counter -ModelId $current.ModelId -Type 'REQ'
        if ($usedT -ge $current.Tokens -or $usedR -ge $current.Requests) {
            Write-Host "⚠ Лимит $($current.Name) исчерпан" -ForegroundColor Yellow
            # Переключение на следующую доступную
            $switched = $false
            for ($i = 0; $i -lt $available.Count; $i++) {
                if ($available[$i].ModelId -eq $current.ModelId) { continue }
                $cand = $available[$i]
                $cUsedT = Get-Counter -ModelId $cand.ModelId -Type 'TOK'
                $cUsedR = Get-Counter -ModelId $cand.ModelId -Type 'REQ'
                if ($cUsedT -lt $cand.Tokens -and $cUsedR -lt $cand.Requests) {
                    $current = $cand
                    $switched = $true
                    break
                }
            }
            if (-not $switched) {
                $available = @(Get-AvailableModels)
                if ($available.Count -eq 0) {
                    Write-Host "Все бесплатные лимиты исчерпаны. Попробуйте позже или добавьте ключи." -ForegroundColor Red
                    break
                }
                $current = $available[0]
            }
            Write-Host "  → Переключено на: $($current.Name)" -ForegroundColor Green
            Show-Status -Current $current -Available @(Get-AvailableModels)
            Write-Host ""
        }

        # Ввод пользователя
        try {
            $userInput = Read-Host "Вы: "
        } catch {
            break  # EOF — выходим корректно
        }
        if ($null -eq $userInput -or $userInput -match '^(exit|quit)$') { break }
        $userInput = $userInput.Trim()
        if ([string]::IsNullOrWhiteSpace($userInput)) { continue }

        $messages += @{ role = 'user'; content = $userInput }

        # Отправка с автопереключением при ошибках лимита
        $answer = $null
        $attempts = 0
        while ($attempts -lt $available.Count + 1) {
            $attempts++
            try {
                $resp = Invoke-ChatRequest -Model $current -Messages $messages

                # Учёт токенов
                if ($resp.usage) {
                    $total = 0
                    if ($null -ne $resp.usage.total_tokens) { $total = [long]$resp.usage.total_tokens }
                    else {
                        $pt = 0; $ct = 0
                        if ($null -ne $resp.usage.prompt_tokens) { $pt = [long]$resp.usage.prompt_tokens }
                        if ($null -ne $resp.usage.completion_tokens) { $ct = [long]$resp.usage.completion_tokens }
                        $total = $pt + $ct
                    }
                    Add-Counter -ModelId $current.ModelId -Type 'TOK' -Delta $total
                }
                Add-Counter -ModelId $current.ModelId -Type 'REQ' -Delta 1

                $answer = $resp.choices[0].message.content
                break
            } catch {
                if ($_.Exception.Message -eq 'LIMIT') {
                    Write-Host "⚠ $($current.Name): лимит исчерпан, переключаюсь..." -ForegroundColor Yellow
                    $switched = $false
                    foreach ($cand in $available) {
                        if ($cand.ModelId -eq $current.ModelId) { continue }
                        $cUsedT = Get-Counter -ModelId $cand.ModelId -Type 'TOK'
                        $cUsedR = Get-Counter -ModelId $cand.ModelId -Type 'REQ'
                        if ($cUsedT -lt $cand.Tokens -and $cUsedR -lt $cand.Requests) {
                            $current = $cand
                            $switched = $true
                            break
                        }
                    }
                    if (-not $switched) {
                        $available = @(Get-AvailableModels)
                        if ($available.Count -eq 0) { break }
                        $current = $available[0]
                    }
                    Write-Host "  → Переключено на: $($current.Name)" -ForegroundColor Green
                    Show-Status -Current $current -Available @(Get-AvailableModels)
                    continue
                } else {
                    Write-Host "⚠ Ошибка API ($($current.Name)): $($_.Exception.Message)" -ForegroundColor Red
                    $answer = $null
                    break
                }
            }
        }

        if ($null -eq $answer) {
            Write-Host "Не удалось получить ответ. Попробуйте ещё раз." -ForegroundColor Yellow
            continue
        }

        # Вывод ответа
        Write-Host ""
        Write-Host ("── $($current.Name) ──────────────────────────────────") -ForegroundColor DarkCyan
        Write-Host $answer -ForegroundColor White
        Write-Host ("─────────────────────────────────────────────────────") -ForegroundColor DarkGray

        $messages += @{ role = 'assistant'; content = $answer }

        # Обновление панели статуса
        Show-Status -Current $current -Available @(Get-AvailableModels)
        Write-Host ""
    }

    Write-Host "До встречи! Настройки в: $EnvFile" -ForegroundColor Gray

} catch {
    Write-Host "Ошибка: $_" -ForegroundColor Red
    exit 1
}
</final_file_content>

IMPORTANT: For any future changes to this file, use the final_file_content shown above as your reference. This content reflects the current state of the file, including any auto-formatting (e.g., if you used single quotes but the formatter converted them to double quotes). Always base your SEARCH/REPLACE operations on this final version to ensure accuracy.