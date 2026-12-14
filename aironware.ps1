# AIRONWARE - Otimizador Windows (script unico para hospedar)
# Uso: irm SEU-ENDERECO | iex   (PowerShell como administrador)
# Perfis: Escritorio Padrao / Escritorio Alto Desempenho /
#         Uso Geral Padrao / Uso Geral Alto Desempenho / Jogos
$ErrorActionPreference = 'SilentlyContinue'
$script:Pasta = Join-Path $env:ProgramData 'AIRONWARE'
$script:PastaBackupStartup = Join-Path $script:Pasta 'inicializacao-desativada'
$script:RegexGuid = '([a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12})'
New-Item -ItemType Directory -Path $script:Pasta -Force | Out-Null

function NomePerfil($Perfil) {
  switch ($Perfil) {
    'Escritorio'     { return 'Escritorio (Padrao)' }
    'EscritorioAlto' { return 'Escritorio Alto Desempenho' }
    'Geral'          { return 'Uso Geral (Padrao)' }
    'GeralAlto'      { return 'Uso Geral Alto Desempenho' }
    'Jogos'          { return 'Jogos' }
    default          { return $Perfil }
  }
}

function NomePlano($Perfil) {
  switch ($Perfil) {
    'Escritorio'     { return 'AIRONWARE - Escritorio' }
    'EscritorioAlto' { return 'AIRONWARE - Escritorio Alto Desempenho' }
    'Geral'          { return 'AIRONWARE - Geral' }
    'GeralAlto'      { return 'AIRONWARE - Geral Alto Desempenho' }
    'Jogos'          { return 'AIRONWARE - Jogos' }
    default          { return "AIRONWARE - $Perfil" }
  }
}

function Obter-PlanoAtivoGuid {
  $saida = (powercfg /getactivescheme) -join ' '
  if ($saida -match $script:RegexGuid) { return $Matches[1] }
  return $null
}

function Obter-DataDriver($Gpu) {
  if ($null -eq $Gpu.DriverDate) { return $null }
  if ($Gpu.DriverDate -is [datetime]) { return $Gpu.DriverDate }
  try {
    return [System.Management.ManagementDateTimeConverter]::ToDateTime([string]$Gpu.DriverDate)
  } catch { return $null }
}

function Verificar-DriverGPU {
  Write-Host "--- Driver de video (GPU) ---"
  $gpus = @(Get-CimInstance Win32_VideoController)
  if ($gpus.Count -eq 0) { Write-Host "Nenhuma GPU encontrada."; return }
  foreach ($gpu in $gpus) {
    $data = Obter-DataDriver $gpu
    if ($data) {
      $meses = [int][math]::Max(0, [math]::Floor(((Get-Date) - $data).TotalDays / 30.44))
      Write-Host ("GPU: " + $gpu.Name + " - driver " + $gpu.DriverVersion + " - data " + $data.ToString('dd/MM/yyyy') + " (ha aprox. $meses mes(es))")
    } else {
      Write-Host ("GPU: " + $gpu.Name + " - driver " + $gpu.DriverVersion + " - data nao informada pelo Windows")
      continue
    }
    if ($gpu.Name -match 'Microsoft Basic|Remote Display|Virtual|Parsec|Citrix|VMware|Hyper-V') {
      Write-Host "  Adaptador basico/virtual: sem alerta de data para este item."
      continue
    }
    if ($data.AddMonths(6) -lt (Get-Date)) {
      $fabricante = 'do fabricante da placa'
      $site = 'site oficial do fabricante (NVIDIA, AMD ou Intel)'
      if ($gpu.Name -match 'NVIDIA|GeForce|RTX|GTX|Quadro') {
        $fabricante = 'NVIDIA'; $site = 'nvidia.com (secao Drivers)'
      } elseif ($gpu.Name -match 'AMD|Radeon') {
        $fabricante = 'AMD'; $site = 'amd.com (secao Suporte/Drivers)'
      } elseif ($gpu.Name -match 'Intel') {
        $fabricante = 'Intel'; $site = 'intel.com (secao Suporte/Drivers)'
      }
      Write-Host "  *** AVISO: driver de video com mais de 6 meses - possivelmente DESATUALIZADO. ***"
      Write-Host ("  Baixe e instale o driver oficial mais recente da " + $fabricante + " em " + $site + ", direto no PC do cliente.")
      Write-Host "  Nao use sites de terceiros de 'atualizador de drivers'."
    } else {
      Write-Host "  Driver de video dentro dos ultimos 6 meses."
    }
  }
}

function Diagnostico {
  $os = Get-CimInstance Win32_OperatingSystem
  $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
  Write-Host "===== AIRONWARE - DIAGNOSTICO ====="
  Write-Host ("Windows: " + $os.Caption + " build " + $os.BuildNumber)
  Write-Host ("CPU: " + $cpu.Name.Trim() + " (" + $cpu.NumberOfCores + " nucleos / " + $cpu.NumberOfLogicalProcessors + " threads)")
  Write-Host ("RAM: " + [math]::Round($os.TotalVisibleMemorySize/1MB,1) + " GB total, " + [math]::Round($os.FreePhysicalMemory/1MB,1) + " GB livre")
  Get-CimInstance Win32_VideoController | ForEach-Object {
    $vram = if ($_.AdapterRAM -gt 0) { [math]::Round($_.AdapterRAM/1GB,1).ToString() + " GB" } else { "compartilhada" }
    $dataDriver = Obter-DataDriver $_
    $textoData = if ($dataDriver) { $dataDriver.ToString('dd/MM/yyyy') } else { "nao informada" }
    Write-Host ("GPU: " + $_.Name + " - VRAM $vram - driver " + $_.DriverVersion + " (data: $textoData)")
  }
  Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
    Write-Host ("Disco " + $_.DeviceID + " livre " + [math]::Round($_.FreeSpace/1GB,1) + " GB de " + [math]::Round($_.Size/1GB,1) + " GB")
  }
  Write-Host ("Plano de energia: " + ((powercfg /getactivescheme) -join ' '))
  Write-Host "Inicializacao:"
  Get-CimInstance Win32_StartupCommand | ForEach-Object { Write-Host (" - " + $_.Name) }
}

function Drivers {
  Verificar-DriverGPU
  Write-Host "Procurando atualizacoes de driver no Windows Update..."
  try {
    $busca = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
    $r = $busca.Search("IsInstalled=0 and Type='Driver'")
    if ($r.Updates.Count -eq 0) { Write-Host "Drivers em dia. Nenhuma atualizacao pendente no Windows Update." }
    else {
      Write-Host ("Atualizacoes de driver disponiveis: " + $r.Updates.Count)
      foreach ($u in $r.Updates) { Write-Host (" - " + $u.Title) }
      Write-Host "Instale em: Configuracoes > Windows Update > Opcoes avancadas > Atualizacoes opcionais."
    }
  } catch { Write-Host "Nao foi possivel consultar o Windows Update agora." }
}

# ---------- Inicializacao do Windows (programas que abrem com o Windows) ----------

function Testar-JaDesativado($ChaveAprovado, $NomeValor) {
  # Item ja desativado pelo Gerenciador de Tarefas (StartupApproved, 1o byte = 3)
  # nao deve ser mexido: senao o Desfazer o reativaria sem o cliente pedir.
  if (-not $ChaveAprovado) { return $false }
  if (-not (Test-Path $ChaveAprovado)) { return $false }
  $item = Get-Item $ChaveAprovado
  if ($item.Property -notcontains $NomeValor) { return $false }
  $bytes = $item.GetValue($NomeValor)
  if ($bytes -is [byte[]] -and $bytes.Length -gt 0 -and $bytes[0] -eq 3) { return $true }
  return $false
}

function Obter-Inicializacao {
  $entradas = @()
  $fontesRegistro = @(
    @{ Chave = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
       Origem = 'Registro HKCU (Run)'
       ChaveAprovado = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' },
    @{ Chave = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'
       Origem = 'Registro HKLM (Run)'
       ChaveAprovado = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' },
    @{ Chave = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
       Origem = 'Registro HKLM 32 bits (Run)'
       ChaveAprovado = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32' }
  )
  foreach ($fonte in $fontesRegistro) {
    if (-not (Test-Path $fonte.Chave)) { continue }
    $item = Get-Item $fonte.Chave
    foreach ($nome in @($item.Property)) {
      $comando = [string]$item.GetValue($nome, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
      $entradas += @{
        Nome = $nome
        Comando = $comando
        Chave = $fonte.Chave
        Origem = $fonte.Origem
        Tipo = 'Registro'
        ValorTipo = [string]$item.GetValueKind($nome)
        JaDesativado = (Testar-JaDesativado $fonte.ChaveAprovado $nome)
      }
    }
  }
  $pastas = @(
    @{ Caminho = [Environment]::GetFolderPath('Startup')
       Origem = 'Pasta Startup do usuario'
       ChaveAprovado = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' },
    @{ Caminho = [Environment]::GetFolderPath('CommonStartup')
       Origem = 'Pasta Startup de todos os usuarios'
       ChaveAprovado = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' }
  )
  foreach ($pasta in $pastas) {
    if (-not $pasta.Caminho -or -not (Test-Path $pasta.Caminho)) { continue }
    foreach ($arquivo in @(Get-ChildItem $pasta.Caminho -File)) {
      if ($arquivo.Extension -notin @('.lnk', '.exe', '.bat', '.cmd', '.url')) { continue }
      $entradas += @{
        Nome = $arquivo.BaseName
        Comando = $arquivo.FullName
        Chave = $pasta.Caminho
        Origem = $pasta.Origem
        Tipo = 'PastaStartup'
        ValorTipo = ''
        Arquivo = $arquivo.Name
        JaDesativado = (Testar-JaDesativado $pasta.ChaveAprovado $arquivo.Name)
      }
    }
  }
  return $entradas
}

function Selecionar-Desativaveis($Perfil, $Entradas) {
  # Lista segura e conservadora: SO itens conhecidos nao essenciais.
  # Qualquer item fora desta lista fica como esta.
  $permitidos = @(
    @{ Rotulo = 'Spotify';                Padrao = 'spotify' },
    @{ Rotulo = 'Discord';                Padrao = 'discord' },
    @{ Rotulo = 'Steam';                  Padrao = '\bsteam\b|steam\.exe' },
    @{ Rotulo = 'Epic Games';             Padrao = 'epic ?games|epicgameslauncher' },
    @{ Rotulo = 'Adobe Creative Cloud';   Padrao = 'adobe creative cloud|creative cloud|ccxprocess|adobeccx' },
    @{ Rotulo = 'EA App / Origin';        Padrao = 'eadesktop|\bea app\b|\borigin\b' },
    @{ Rotulo = 'Battle.net';             Padrao = 'battle\.net|battlenet' },
    @{ Rotulo = 'Ubisoft Connect';        Padrao = 'ubisoft|\buplay\b' },
    @{ Rotulo = 'GOG Galaxy';             Padrao = 'gog ?galaxy|goggalaxy' },
    @{ Rotulo = 'Riot Client';            Padrao = 'riot ?client|riotclient' }
  )
  if ($Perfil -eq 'Jogos') {
    # OneDrive e ferramentas de trabalho/reuniao so saem no perfil Jogos.
    # Nos perfis Escritorio e Uso Geral eles sao mantidos.
    $permitidos += @{ Rotulo = 'OneDrive (somente perfil Jogos)'; Padrao = 'onedrive' }
    $permitidos += @{ Rotulo = 'Microsoft Teams'; Padrao = 'microsoft teams|\bteams\b' }
    $permitidos += @{ Rotulo = 'Zoom';            Padrao = '\bzoom\b|zoom\.exe' }
    $permitidos += @{ Rotulo = 'Slack';           Padrao = '\bslack\b|slack\.exe' }
    $permitidos += @{ Rotulo = 'Skype';           Padrao = 'skype' }
  }
  # NUNCA desativar: antivirus/seguranca, drivers, audio, touchpad,
  # sincronizacao essencial. Esta lista vence a lista de permitidos.
  $bloqueados = @(
    'defender', 'securityhealth', 'antivirus', '\bavast\b', '\bavg\b',
    'kaspersky', '\bnorton\b', 'mcafee', '\beset\b', 'bitdefender',
    'sophos', 'trend ?micro', 'realtek', 'synaptics', '\belan\b',
    'touchpad', '\bnvidia\b', '\bamd\b', '\bintel\b', 'logitech',
    'dropbox', 'google ?drive|googledrive', 'icloud'
  )
  if ($Perfil -ne 'Jogos') { $bloqueados += 'onedrive' }

  $selecionados = @()
  foreach ($entrada in @($Entradas)) {
    if ($entrada.JaDesativado) { continue }
    $texto = ($entrada.Nome + ' ' + $entrada.Comando).ToLower()
    $bloqueado = $false
    foreach ($padrao in $bloqueados) {
      if ($texto -match $padrao) { $bloqueado = $true; break }
    }
    if ($bloqueado) { continue }
    foreach ($item in $permitidos) {
      if ($texto -match $item.Padrao) {
        $entrada['Rotulo'] = $item.Rotulo
        $selecionados += $entrada
        break
      }
    }
  }
  return $selecionados
}

function Desativar-Inicializacao($Selecionados) {
  # Registro: remove o valor da chave Run (nome/comando/chave salvos no estado).
  # Pasta Startup: move o atalho para a pasta de backup do AIRONWARE.
  # Nos dois casos o Desfazer restaura exatamente como estava.
  $desativados = @()
  foreach ($entrada in @($Selecionados)) {
    try {
      if ($entrada.Tipo -eq 'Registro') {
        Remove-ItemProperty -Path $entrada.Chave -Name $entrada.Nome -ErrorAction Stop
        $desativados += $entrada
        Write-Host ("Desativado na inicializacao: " + $entrada.Nome + " (" + $entrada.Origem + ")")
      } elseif ($entrada.Tipo -eq 'PastaStartup') {
        New-Item -ItemType Directory -Path $script:PastaBackupStartup -Force | Out-Null
        $destinoBackup = Join-Path $script:PastaBackupStartup $entrada.Arquivo
        if (Test-Path $destinoBackup) {
          $destinoBackup = Join-Path $script:PastaBackupStartup ((Get-Date -Format 'yyyyMMdd-HHmmss-') + $entrada.Arquivo)
        }
        if (Test-Path $destinoBackup) {
          $destinoBackup = Join-Path $script:PastaBackupStartup (([guid]::NewGuid().ToString().Substring(0, 8) + '-') + $entrada.Arquivo)
        }
        Move-Item -Path $entrada.Comando -Destination $destinoBackup -ErrorAction Stop
        $entrada['ArquivoBackup'] = $destinoBackup
        $entrada['DestinoOriginal'] = $entrada.Comando
        $desativados += $entrada
        Write-Host ("Desativado na inicializacao: " + $entrada.Nome + " (" + $entrada.Origem + ")")
      }
    } catch {
      Write-Host ("Nao foi possivel desativar: " + $entrada.Nome + " - " + $_.Exception.Message)
    }
  }
  return $desativados
}

function Restaurar-Inicializacao($Registros) {
  $falhas = 0
  foreach ($reg in @($Registros)) {
    if ($null -eq $reg) { continue }
    try {
      if ($reg.Tipo -eq 'Registro') {
        if (-not (Test-Path $reg.Chave)) { New-Item -Path $reg.Chave -Force | Out-Null }
        $tipoValor = 'String'
        if ($reg.ValorTipo -in @('String', 'ExpandString')) { $tipoValor = $reg.ValorTipo }
        New-ItemProperty -Path $reg.Chave -Name $reg.Nome -Value $reg.Comando -PropertyType $tipoValor -Force -ErrorAction Stop | Out-Null
        Write-Host ("Inicializacao restaurada: " + $reg.Nome + " (" + $reg.Origem + ")")
      } elseif ($reg.Tipo -eq 'PastaStartup') {
        if (-not $reg.ArquivoBackup -or -not (Test-Path $reg.ArquivoBackup)) {
          Write-Host ("Backup nao encontrado para restaurar: " + $reg.Nome)
          $falhas++
          continue
        }
        $destino = $reg.DestinoOriginal
        if (-not $destino) { $destino = Join-Path $reg.Chave $reg.Arquivo }
        if (Test-Path $destino) {
          Write-Host ("Ja existe arquivo no destino, nao sobrescrevi: " + $destino)
          $falhas++
          continue
        }
        $pastaDestino = Split-Path $destino -Parent
        if (-not (Test-Path $pastaDestino)) { New-Item -ItemType Directory -Path $pastaDestino -Force | Out-Null }
        Move-Item -Path $reg.ArquivoBackup -Destination $destino -ErrorAction Stop
        Write-Host ("Inicializacao restaurada: " + $reg.Nome + " (" + $reg.Origem + ")")
      }
    } catch {
      $falhas++
      Write-Host ("Falha ao restaurar " + $reg.Nome + ": " + $_.Exception.Message)
    }
  }
  return $falhas
}

# ---------- Energia ----------

function Energia($Perfil) {
  # Bases: Equilibrado 381b4222..., Alto Desempenho 8c5e7fda...,
  # Desempenho Maximo (Ultimate) e9a42b02... (Jogos, com reserva p/ Alto).
  $base = switch ($Perfil) {
    'Jogos'          { 'e9a42b02-d5df-448d-aa00-03f14749eb61' }
    'EscritorioAlto' { '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' }
    'GeralAlto'      { '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' }
    default          { '381b4222-f694-41f0-9685-ff5bb260df2e' }
  }
  $nome = NomePlano $Perfil
  # Remove planos antigos com o MESMO nome exato (entre parenteses no
  # powercfg /list), sem apagar a variante Padrao/Alto Desempenho vizinha.
  $padraoNome = '\(' + [regex]::Escape($nome) + '\)'
  $existentes = @()
  foreach ($linha in @(powercfg /list)) {
    if ($linha -match $padraoNome -and $linha -match $script:RegexGuid) {
      $existentes += $Matches[1]
    }
  }
  $ativo = Obter-PlanoAtivoGuid
  if ($ativo -and ($existentes -contains $ativo)) {
    # Plano ativo nao pode ser apagado: volta ao Equilibrado antes.
    powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e | Out-Null
  }
  foreach ($guidAntigo in $existentes) { powercfg /delete $guidAntigo | Out-Null }
  $saida = (powercfg /duplicatescheme $base) -join ' '
  if ($saida -notmatch $script:RegexGuid) {
    $saida = (powercfg /duplicatescheme 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c) -join ' '
  }
  if ($saida -notmatch $script:RegexGuid) {
    Write-Host "Nao foi possivel criar o plano de energia '$nome'."
    return
  }
  $guid = $Matches[1]
  powercfg /changename $guid $nome "Plano criado pelo AIRONWARE Otimizador - perfil $(NomePerfil $Perfil)"
  powercfg /setactive $guid
  switch ($Perfil) {
    'Escritorio' {
      powercfg /change monitor-timeout-ac 10; powercfg /change monitor-timeout-dc 5
      powercfg /change standby-timeout-ac 30; powercfg /change standby-timeout-dc 15
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 5
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 5
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 100
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 80
    }
    'EscritorioAlto' {
      # Alto Desempenho na tomada (CPU minima 50%, tela longa, sem suspensao);
      # bateria continua economica.
      powercfg /change monitor-timeout-ac 30; powercfg /change monitor-timeout-dc 5
      powercfg /change standby-timeout-ac 0;  powercfg /change standby-timeout-dc 15
      powercfg /change hibernate-timeout-ac 0
      powercfg /change disk-timeout-ac 0
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 50
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 5
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 100
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 80
      powercfg /setacvalueindex $guid SUB_PCIEXPRESS ASPM 0
    }
    'Geral' {
      powercfg /change monitor-timeout-ac 15; powercfg /change monitor-timeout-dc 10
      powercfg /change standby-timeout-ac 0;  powercfg /change standby-timeout-dc 30
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 10
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 5
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 100
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 100
    }
    'GeralAlto' {
      # Alto Desempenho na tomada (CPU minima 100%, tela e suspensao nunca);
      # bateria continua economica.
      powercfg /change monitor-timeout-ac 0;  powercfg /change monitor-timeout-dc 10
      powercfg /change standby-timeout-ac 0;  powercfg /change standby-timeout-dc 30
      powercfg /change hibernate-timeout-ac 0
      powercfg /change disk-timeout-ac 0
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 100
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 5
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 100
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 80
      powercfg /setacvalueindex $guid SUB_PCIEXPRESS ASPM 0
    }
    'Jogos' {
      powercfg /change monitor-timeout-ac 0;  powercfg /change monitor-timeout-dc 15
      powercfg /change standby-timeout-ac 0;  powercfg /change standby-timeout-dc 0
      powercfg /change hibernate-timeout-ac 0
      powercfg /change disk-timeout-ac 0
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 100
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMIN 50
      powercfg /setacvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 100
      powercfg /setdcvalueindex $guid SUB_PROCESSOR PROCTHROTTLEMAX 100
      powercfg /setacvalueindex $guid SUB_PCIEXPRESS ASPM 0
      powercfg /setacvalueindex $guid 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0
    }
  }
  powercfg /setactive $guid
  Write-Host "Plano de energia '$nome' criado e ativado."
}

# ---------- Otimizar / Desfazer ----------

function Otimizar($Perfil) {
  $nomePerfil = NomePerfil $Perfil
  Write-Host "===== PERFIL: $nomePerfil ====="
  Diagnostico
  $entradasStartup = @(Obter-Inicializacao)
  $candidatos = @(Selecionar-Desativaveis $Perfil $entradasStartup)
  Write-Host ""
  Write-Host "--- Inicializacao do Windows ---"
  if ($candidatos.Count -eq 0) {
    Write-Host "Nenhum programa nao essencial conhecido para desativar neste perfil."
  } else {
    Write-Host "Estes programas NAO essenciais podem ser desativados da inicializacao"
    Write-Host "(reversivel pela opcao Desfazer; antivirus, drivers, audio, touchpad"
    Write-Host "e sincronizacao essencial nunca sao desativados):"
    foreach ($candidato in $candidatos) {
      Write-Host (" - " + $candidato.Nome + " [" + $candidato.Origem + "]")
      $comando = [string]$candidato.Comando
      if ($comando.Length -gt 110) { $comando = $comando.Substring(0, 110) + '...' }
      Write-Host ("     " + $comando)
    }
  }
  $r = Read-Host "Aplicar as otimizacoes do perfil $nomePerfil? (S/N)"
  if ($r -notmatch '^[Ss]') { Write-Host "Cancelado. Nada foi alterado."; return }
  $desativarStartup = $false
  if ($candidatos.Count -gt 0) {
    $r2 = Read-Host "Desativar tambem os $($candidatos.Count) item(ns) de inicializacao listados acima? (S/N)"
    if ($r2 -match '^[Ss]') { $desativarStartup = $true }
    else { Write-Host "Inicializacao mantida como esta." }
  }
  Enable-ComputerRestore -Drive $env:SystemDrive
  try {
    Checkpoint-Computer -Description "AIRONWARE antes da otimizacao $nomePerfil" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
    Write-Host "Ponto de restauracao criado."
  } catch {
    Write-Host "Aviso: nao foi possivel criar ponto de restauracao agora (pode ja existir um recente). Continuando com o estado salvo para o Desfazer."
  }
  $gameBar = Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar'
  $estado = @{
    Perfil = $Perfil
    DataOtimizacao = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    PlanoEnergia = Obter-PlanoAtivoGuid
    GameMode = $gameBar.AllowAutoGameMode
    GameModeAuto = $gameBar.AutoGameModeEnabled
    InicializacaoDesativada = @()
  }
  if ($desativarStartup) {
    $estado.InicializacaoDesativada = @(Desativar-Inicializacao $candidatos)
  }
  $estado | ConvertTo-Json -Depth 6 | Out-File (Join-Path $script:Pasta 'estado-anterior.json') -Encoding UTF8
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
  Write-Host "Concluido. Para voltar atras (plano de energia, Modo de Jogo e inicializacao), use a opcao 8 do menu."
}

function Desfazer {
  $arquivo = Join-Path $script:Pasta 'estado-anterior.json'
  if (-not (Test-Path $arquivo)) { Write-Host "Nenhuma otimizacao registrada para desfazer."; return }
  $estado = Get-Content $arquivo -Raw | ConvertFrom-Json
  if ($estado.Perfil) {
    Write-Host ("Desfazendo otimizacao do perfil " + (NomePerfil $estado.Perfil) + " de " + $estado.DataOtimizacao + "...")
  }
  $falhas = 0
  if ($estado.PlanoEnergia) {
    powercfg /setactive $estado.PlanoEnergia | Out-Null
    Write-Host "Plano de energia anterior reativado."
  }
  if ($null -ne $estado.GameMode) {
    New-Item -Path 'HKCU:\Software\Microsoft\GameBar' -Force | Out-Null
    Set-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AllowAutoGameMode -Value $estado.GameMode
  } else {
    Remove-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AllowAutoGameMode
  }
  if ($estado.PSObject.Properties.Name -contains 'GameModeAuto') {
    if ($null -ne $estado.GameModeAuto) {
      New-Item -Path 'HKCU:\Software\Microsoft\GameBar' -Force | Out-Null
      Set-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AutoGameModeEnabled -Value $estado.GameModeAuto
    } else {
      Remove-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AutoGameModeEnabled
    }
  }
  if (($estado.PSObject.Properties.Name -contains 'InicializacaoDesativada') -and $estado.InicializacaoDesativada) {
    $falhas = Restaurar-Inicializacao @($estado.InicializacaoDesativada)
  }
  if ($falhas -eq 0) {
    Write-Host "Configuracoes anteriores restauradas (plano de energia, Modo de Jogo e inicializacao)."
    $arquivoDesfeito = Join-Path $script:Pasta 'estado-anterior.desfeito.json'
    if (Test-Path $arquivoDesfeito) { Remove-Item $arquivoDesfeito -Force }
    Rename-Item -Path $arquivo -NewName 'estado-anterior.desfeito.json' -Force
  } else {
    Write-Host "Restauracao parcial: $falhas item(ns) de inicializacao nao restaurados. Estado mantido em $arquivo para tentar de novo."
  }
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
  Write-Host "  2 - Perfil ESCRITORIO PADRAO"
  Write-Host "  3 - Perfil ESCRITORIO ALTO DESEMPENHO"
  Write-Host "  4 - Perfil USO GERAL PADRAO"
  Write-Host "  5 - Perfil USO GERAL ALTO DESEMPENHO"
  Write-Host "  6 - Perfil JOGOS"
  Write-Host "  7 - Verificar drivers (inclui data do driver da GPU)"
  Write-Host "  8 - Desfazer ultima otimizacao (plano + inicializacao)"
  Write-Host "  0 - Sair"
  $op = Read-Host "Escolha uma opcao"
  switch ($op) {
    '1' { Diagnostico }
    '2' { Otimizar 'Escritorio' }
    '3' { Otimizar 'EscritorioAlto' }
    '4' { Otimizar 'Geral' }
    '5' { Otimizar 'GeralAlto' }
    '6' { Otimizar 'Jogos' }
    '7' { Drivers }
    '8' { Desfazer }
    '0' { }
    default { Write-Host "Opcao invalida." }
  }
} while ($op -ne '0')
