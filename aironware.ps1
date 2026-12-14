# AIRONWARE - Otimizador Windows (script unico para hospedar)
# Uso: irm SEU-ENDERECO | iex   (PowerShell como administrador)
$ErrorActionPreference = 'SilentlyContinue'
$script:Pasta = Join-Path $env:ProgramData 'AIRONWARE'
New-Item -ItemType Directory -Path $script:Pasta -Force | Out-Null

function Diagnostico {
  $os = Get-CimInstance Win32_OperatingSystem
  $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
  Write-Host "===== AIRONWARE - DIAGNOSTICO ====="
  Write-Host ("Windows: " + $os.Caption + " build " + $os.BuildNumber)
  Write-Host ("CPU: " + $cpu.Name.Trim() + " (" + $cpu.NumberOfCores + " nucleos / " + $cpu.NumberOfLogicalProcessors + " threads)")
  Write-Host ("RAM: " + [math]::Round($os.TotalVisibleMemorySize/1MB,1) + " GB total, " + [math]::Round($os.FreePhysicalMemory/1MB,1) + " GB livre")
  Get-CimInstance Win32_VideoController | ForEach-Object {
    $vram = if ($_.AdapterRAM -gt 0) { [math]::Round($_.AdapterRAM/1GB,1).ToString() + " GB" } else { "compartilhada" }
    Write-Host ("GPU: " + $_.Name + " - VRAM $vram - driver " + $_.DriverVersion)
  }
  Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
    Write-Host ("Disco " + $_.DeviceID + " livre " + [math]::Round($_.FreeSpace/1GB,1) + " GB de " + [math]::Round($_.Size/1GB,1) + " GB")
  }
  Write-Host ("Plano de energia: " + ((powercfg /getactivescheme) -join ' '))
  Write-Host "Inicializacao:"
  Get-CimInstance Win32_StartupCommand | ForEach-Object { Write-Host (" - " + $_.Name) }
}

function Drivers {
  Write-Host "Procurando atualizacoes de driver no Windows Update..."
  try {
    $busca = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
    $r = $busca.Search("IsInstalled=0 and Type='Driver'")
    if ($r.Updates.Count -eq 0) { Write-Host "Drivers em dia. Nenhuma atualizacao pendente." }
    else {
      Write-Host ("Atualizacoes de driver disponiveis: " + $r.Updates.Count)
      foreach ($u in $r.Updates) { Write-Host (" - " + $u.Title) }
      Write-Host "Instale em: Configuracoes > Windows Update > Opcoes avancadas > Atualizacoes opcionais."
    }
  } catch { Write-Host "Nao foi possivel consultar o Windows Update agora." }
}

function Energia($Perfil) {
  $base = if ($Perfil -eq 'Jogos') { 'e9a42b02-d5df-448d-aa00-03f14749eb61' } else { '381b4222-f694-41f0-9685-ff5bb260df2e' }
  $nome = "AIRONWARE - $Perfil"
  powercfg /list | Select-String $nome | ForEach-Object {
    if ($_ -match '([a-f0-9-]{36})') { powercfg /delete $matches[1] | Out-Null }
  }
  $saida = powercfg /duplicatescheme $base
  if ($saida -notmatch '([a-f0-9-]{36})') { $saida = powercfg /duplicatescheme 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c }
  $guid = $matches[1]
  powercfg /changename $guid $nome "Plano criado pelo AIRONWARE Otimizador - perfil $Perfil"
  powercfg /setactive $guid
  switch ($Perfil) {
    'Escritorio' {
      powercfg /change monitor-timeout-ac 10; powercfg /change monitor-timeout-dc 5
      powercfg /change standby-timeout-ac 30; powercfg /change standby-timeout-dc 15
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 5
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 5
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 80
    }
    'Geral' {
      powercfg /change monitor-timeout-ac 15; powercfg /change monitor-timeout-dc 10
      powercfg /change standby-timeout-ac 0;  powercfg /change standby-timeout-dc 30
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 10
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 5
    }
    'Jogos' {
      powercfg /change monitor-timeout-ac 0;  powercfg /change monitor-timeout-dc 15
      powercfg /change standby-timeout-ac 0;  powercfg /change standby-timeout-dc 0
      powercfg /change disk-timeout-ac 0
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 100
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 50
      powercfg /setacvalueindex $guid SUB_PCIEXPRESS ASPM 0
      powercfg /setacvalueindex $guid 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0
    }
  }
  powercfg /setactive $guid
  Write-Host "Plano de energia '$nome' criado e ativado."
}

function Otimizar($Perfil) {
  Write-Host "===== PERFIL: $Perfil ====="
  Diagnostico
  $r = Read-Host "Aplicar as otimizacoes do perfil $Perfil? (S/N)"
  if ($r -notmatch '^[Ss]') { Write-Host "Cancelado. Nada foi alterado."; return }
  Enable-ComputerRestore -Drive $env:SystemDrive
  Checkpoint-Computer -Description "AIRONWARE antes da otimizacao $Perfil" -RestorePointType MODIFY_SETTINGS
  $estado = @{
    PlanoEnergia = ((powercfg /getactivescheme) -replace '.*GUID: ([a-f0-9-]+).*','$1')
    GameMode = (Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AllowAutoGameMode).AllowAutoGameMode
  }
  $estado | ConvertTo-Json | Out-File (Join-Path $script:Pasta 'estado-anterior.json') -Encoding UTF8
  Get-ChildItem $env:TEMP -Recurse -Force | Remove-Item -Recurse -Force
  Clear-RecycleBin -Force
  Write-Host "Temporarios e lixeira limpos."
  Energia $Perfil
  if ($Perfil -eq 'Jogos') {
    New-Item -Path 'HKCU:\Software\Microsoft\GameBar' -Force | Out-Null
    Set-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AllowAutoGameMode -Value 1
    Set-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AutoGameModeEnabled -Value 1
    Write-Host "Modo de Jogo ativado."
  }
  Drivers
  Write-Host "Concluido. Para voltar atras, use a opcao 5 do menu."
}

function Desfazer {
  $arquivo = Join-Path $script:Pasta 'estado-anterior.json'
  if (-not (Test-Path $arquivo)) { Write-Host "Nenhuma otimizacao registrada para desfazer."; return }
  $estado = Get-Content $arquivo -Raw | ConvertFrom-Json
  if ($estado.PlanoEnergia) { powercfg /setactive $estado.PlanoEnergia }
  if ($null -ne $estado.GameMode) { Set-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AllowAutoGameMode -Value $estado.GameMode }
  Write-Host "Configuracoes anteriores restauradas."
}

# Exige administrador
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Write-Host "Abra o PowerShell como administrador e rode o comando de novo."; return }

do {
  Write-Host ""
  Write-Host "============================================"
  Write-Host "  AIRONWARE - OTIMIZADOR WINDOWS"
  Write-Host "============================================"
  Write-Host "  1 - Diagnostico (nao altera nada)"
  Write-Host "  2 - Perfil ESCRITORIO"
  Write-Host "  3 - Perfil USO GERAL"
  Write-Host "  4 - Perfil JOGOS"
  Write-Host "  5 - Desfazer ultima otimizacao"
  Write-Host "  6 - Verificar atualizacoes de driver"
  Write-Host "  0 - Sair"
  $op = Read-Host "Escolha uma opcao"
  switch ($op) {
    '1' { Diagnostico }
    '2' { Otimizar 'Escritorio' }
    '3' { Otimizar 'Geral' }
    '4' { Otimizar 'Jogos' }
    '5' { Desfazer }
    '6' { Drivers }
  }
} while ($op -ne '0')
