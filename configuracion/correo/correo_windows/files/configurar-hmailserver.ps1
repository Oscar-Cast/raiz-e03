[CmdletBinding(SupportsShouldProcess)]
param($AdminPass, $Dominio, $NombreSmtp, $Selector, $LlaveDkim, $CertTls, $ClaveTls,
      $PuertosJson, $RangosJson, [bool]$UsarAd, $AdNetbios, [string[]]$Buzones, $AliasJson,
      $CuentasJson, $ListasJson, $RetirarJson,
      $RelayServidor, [int]$RelayPuerto, $RelayUsuario, $RelayPass, [bool]$RelayRotar)
# Configura hMailServer por su API COM. Solo cambia lo que difiere (idempotente) y respeta --check.
$ErrorActionPreference = 'Stop'
$Ansible.Changed = $false
$prueba = [bool]$Ansible.CheckMode
$cambios = [System.Collections.Generic.List[string]]::new()
$reiniciar = $false

function Set-Si($obj, [string]$prop, $valor, [string]$donde) {
  if ($obj.$prop -ne $valor) {
    if (-not $prueba) { $obj.$prop = $valor }
    $script:cambios.Add("$donde.$prop")
    return $true
  }
  return $false
}
function Guardar($obj, [bool[]]$marcas, [bool]$nuevo) {
  if (($nuevo -or ($marcas -contains $true)) -and -not $prueba) { $obj.Save() }
}

$app = New-Object -ComObject hMailServer.Application
if (-not $app.Authenticate('Administrator', $AdminPass)) { throw 'No pude autenticar en hMailServer' }
$s = $app.Settings

# --- Servidor ---
Set-Si $s HostName $NombreSmtp 'servidor' | Out-Null
Set-Si $s ServicePOP3 $false 'servidor' | Out-Null
Set-Si $s SMTPRelayer $RelayServidor 'servidor' | Out-Null
if ($RelayServidor) {
  Set-Si $s SMTPRelayerPort $RelayPuerto 'relay' | Out-Null
  Set-Si $s SMTPRelayerRequiresAuthentication ([bool]$RelayUsuario) 'relay' | Out-Null
  Set-Si $s SMTPRelayerUsername $RelayUsuario 'relay' | Out-Null
  Set-Si $s SMTPRelayerConnectionSecurity 3 'relay' | Out-Null
  # La contraseña no se puede leer para comparar: se envía si cambió el relay o si se pide rotarla
  if ($RelayPass -and ($cambios.Contains('servidor.SMTPRelayer') -or $RelayRotar)) {
    if (-not $prueba) { $s.SetSMTPRelayerPassword($RelayPass) }
    $cambios.Add('relay.contraseña')
  }
}

# --- Certificado TLS ---
$cert = $null
for ($i = 0; $i -lt $s.SSLCertificates.Count; $i++) {
  if ($s.SSLCertificates.Item($i).Name -eq 'laboratorio') { $cert = $s.SSLCertificates.Item($i) }
}
$certNuevo = -not $cert
if ($certNuevo) {
  $cambios.Add('tls.certificado'); $reiniciar = $true
  if (-not $prueba) { $cert = $s.SSLCertificates.Add(); $cert.Name = 'laboratorio' }
}
if ($cert) {
  $m = @((Set-Si $cert CertificateFile $CertTls 'tls'), (Set-Si $cert PrivateKeyFile $ClaveTls 'tls'))
  if ($m -contains $true) { $reiniciar = $true }
  Guardar $cert $m $certNuevo
}
$certId = if ($cert) { $cert.ID } else { 0 }

# --- Puertos: STARTTLS donde se pide; POP3 fuera ---
$deseados = $PuertosJson | ConvertFrom-Json
for ($i = $s.TCPIPPorts.Count - 1; $i -ge 0; $i--) {
  $p = $s.TCPIPPorts.Item($i)
  if ($p.Protocol -eq 3) {
    $cambios.Add("puerto $($p.PortNumber) POP3 borrado"); $reiniciar = $true
    if (-not $prueba) { $s.TCPIPPorts.DeleteByDBID($p.ID) }
  }
}
foreach ($d in $deseados) {
  $p = $null
  for ($i = 0; $i -lt $s.TCPIPPorts.Count; $i++) {
    if ($s.TCPIPPorts.Item($i).PortNumber -eq $d.puerto) { $p = $s.TCPIPPorts.Item($i) }
  }
  $nuevo = -not $p
  if ($nuevo) {
    $cambios.Add("puerto $($d.puerto) creado"); $reiniciar = $true
    if ($prueba) { continue }
    $p = $s.TCPIPPorts.Add(); $p.PortNumber = $d.puerto; $p.Address = '0.0.0.0'
  }
  $m = @(
    (Set-Si $p Protocol ([int]$d.protocolo) "puerto $($d.puerto)"),
    (Set-Si $p ConnectionSecurity ([int]$d.seguridad) "puerto $($d.puerto)")
  )
  if ([int]$d.seguridad -ne 0) { $m += (Set-Si $p SSLCertificateID $certId "puerto $($d.puerto)") }
  if ($m -contains $true) { $reiniciar = $true }
  Guardar $p $m $nuevo
}

# --- Rangos de seguridad: sin relay abierto y autenticación solo con TLS ---
foreach ($r in ($RangosJson | ConvertFrom-Json)) {
  $sr = $null
  try { $sr = $s.SecurityRanges.ItemByName($r.nombre) } catch { }
  $nuevo = -not $sr
  if ($nuevo) {
    $cambios.Add("rango $($r.nombre) creado")
    if ($prueba) { continue }
    $sr = $s.SecurityRanges.Add(); $sr.Name = $r.nombre
  }
  $n = "rango $($r.nombre)"
  $m = @(
    (Set-Si $sr LowerIP $r.desde $n), (Set-Si $sr UpperIP $r.hasta $n), (Set-Si $sr Priority ([int]$r.prioridad) $n),
    (Set-Si $sr AllowSMTPConnections $true $n), (Set-Si $sr AllowIMAPConnections $true $n),
    (Set-Si $sr AllowPOP3Connections $false $n),
    (Set-Si $sr AllowDeliveryFromLocalToLocal $true $n), (Set-Si $sr AllowDeliveryFromLocalToRemote $true $n),
    (Set-Si $sr AllowDeliveryFromRemoteToLocal $true $n), (Set-Si $sr AllowDeliveryFromRemoteToRemote $false $n),
    (Set-Si $sr RequireSMTPAuthLocalToLocal ([bool]$r.autenticar_local_a_local) $n),
    (Set-Si $sr RequireSMTPAuthLocalToExternal ([bool]$r.autenticar_local_a_externo) $n),
    (Set-Si $sr RequireSMTPAuthExternalToLocal $false $n),
    (Set-Si $sr RequireSMTPAuthExternalToExternal $true $n),
    (Set-Si $sr RequireSSLTLSForAuth ([bool]$r.tls_para_autenticar) $n),
    (Set-Si $sr IsForwardingRelay $false $n), (Set-Si $sr Expires $false $n)
  )
  Guardar $sr $m $nuevo
}

# --- Dominio y DKIM ---
$dom = $null
try { $dom = $app.Domains.ItemByName($Dominio) } catch { }
$domNuevo = -not $dom
if ($domNuevo) {
  $cambios.Add("dominio $Dominio creado")
  if (-not $prueba) { $dom = $app.Domains.Add(); $dom.Name = $Dominio }
}
if ($dom) {
  $m = @(
    (Set-Si $dom Active $true 'dominio'),
    (Set-Si $dom DKIMSignEnabled $true 'dominio'),
    (Set-Si $dom DKIMSelector $Selector 'dominio'),
    (Set-Si $dom DKIMPrivateKeyFile $LlaveDkim 'dominio'),
    (Set-Si $dom DKIMHeaderCanonicalizationMethod 2 'dominio'),  # relaxed
    (Set-Si $dom DKIMBodyCanonicalizationMethod 2 'dominio'),    # relaxed
    (Set-Si $dom DKIMSigningAlgorithm 2 'dominio')                # SHA-256
  )
  if ($UsarAd) { $m += (Set-Si $dom ADDomainName $AdNetbios 'dominio') }
  Guardar $dom $m $domNuevo

  # --- Buzones (autenticados contra AD) ---
  foreach ($uid in $Buzones) {
    $dir = "$uid@$Dominio"
    $a = $null
    try { $a = $dom.Accounts.ItemByAddress($dir) } catch { }
    $nueva = -not $a
    if ($nueva) {
      $cambios.Add("buzón $dir creado")
      if ($prueba) { continue }
      $a = $dom.Accounts.Add(); $a.Address = $dir
    }
    $ma = @((Set-Si $a Active $true $dir))
    if ($UsarAd) {
      $ma += (Set-Si $a IsAD $true $dir)
      $ma += (Set-Si $a ADDomain $AdNetbios $dir)
      $ma += (Set-Si $a ADUsername $uid $dir)
    }
    Guardar $a $ma $nueva
  }

  # --- Alias (dmarc@, postmaster@) ---
  $alias = $AliasJson | ConvertFrom-Json
  foreach ($nombre in $alias.PSObject.Properties.Name) {
    $de = "$nombre@$Dominio"; $a = "$($alias.$nombre)@$Dominio"
    $al = $null
    try { $al = $dom.Aliases.ItemByName($de) } catch { }
    $nuevo = -not $al
    if ($nuevo) {
      $cambios.Add("alias $de creado")
      if ($prueba) { continue }
      $al = $dom.Aliases.Add(); $al.Name = $de
    }
    $m = @((Set-Si $al Value $a $de), (Set-Si $al Active $true $de))
    Guardar $al $m $nuevo
  }
}

if ($dom) {
  # --- Cuentas locales de servicio (no AD); la contraseña se valida sin leerla ---
  # (PowerShell 5.1 entrega "[]" de ConvertFrom-Json como un solo objeto: ForEach-Object lo desenrolla)
  foreach ($c in @(($CuentasJson | ConvertFrom-Json) | ForEach-Object { $_ })) {
    $dir = "$($c.usuario)@$Dominio"
    $a = $null
    try { $a = $dom.Accounts.ItemByAddress($dir) } catch { }
    $nueva = -not $a
    if ($nueva) {
      $cambios.Add("cuenta $dir creada")
      if ($prueba) { continue }
      $a = $dom.Accounts.Add(); $a.Address = $dir
    }
    $ma = @((Set-Si $a Active $true $dir), (Set-Si $a IsAD $false $dir))
    if ($nueva -or -not $a.ValidatePassword($c.password)) {
      if (-not $prueba) { $a.Password = $c.password }
      $cambios.Add("$dir.contraseña"); $ma += $true
    }
    Guardar $a $ma $nueva
  }

  # --- Listas de distribución (solo correo autenticado) ---
  $listas = $ListasJson | ConvertFrom-Json
  foreach ($nombre in $listas.PSObject.Properties.Name) {
    $dirLista = "$nombre@$Dominio"
    $dl = $null
    try { $dl = $dom.DistributionLists.ItemByAddress($dirLista) } catch { }
    $nueva = -not $dl
    if ($nueva) {
      $cambios.Add("lista $dirLista creada")
      if ($prueba) { continue }
      $dl = $dom.DistributionLists.Add(); $dl.Address = $dirLista
    }
    $m = @((Set-Si $dl Active $true $dirLista), (Set-Si $dl Mode 0 $dirLista), (Set-Si $dl RequireSMTPAuth $true $dirLista))
    Guardar $dl $m $nueva
    $deseados = @($listas.$nombre | ForEach-Object { "$_@$Dominio" })
    $actuales = @()
    for ($i = $dl.Recipients.Count - 1; $i -ge 0; $i--) {
      $r = $dl.Recipients.Item($i)
      if ($deseados -notcontains $r.RecipientAddress) {
        $cambios.Add("$dirLista sin $($r.RecipientAddress)")
        if (-not $prueba) { $dl.Recipients.DeleteByDBID($r.ID) }
      } else { $actuales += $r.RecipientAddress }
    }
    foreach ($d in $deseados) {
      if ($actuales -notcontains $d) {
        $cambios.Add("$dirLista con $d")
        if (-not $prueba) { $r = $dl.Recipients.Add(); $r.RecipientAddress = $d; $r.Save() }
      }
    }
  }
}

# --- Retirar lo que ya no vive aquí (reparto por sitio: ti@, monitoreo@ y alias pasaron al Linux) ---
$ret = $RetirarJson | ConvertFrom-Json
$declarados = @($Buzones) + @(@(($CuentasJson | ConvertFrom-Json) | ForEach-Object { $_ }) | ForEach-Object { $_.usuario })
foreach ($nombre in @($ret.rangos)) {
  if (-not $nombre -or @(($RangosJson | ConvertFrom-Json).nombre) -contains $nombre) { continue }
  $sr = $null
  try { $sr = $s.SecurityRanges.ItemByName($nombre) } catch { }
  if ($sr) { $cambios.Add("rango $nombre quitado"); if (-not $prueba) { $s.SecurityRanges.DeleteByDBID($sr.ID) } }
}
if ($dom) {
  foreach ($u in @($ret.cuentas)) {
    if (-not $u -or $declarados -contains $u) { continue }
    $dir = "$u@$Dominio"; $a = $null
    try { $a = $dom.Accounts.ItemByAddress($dir) } catch { }
    if ($a) { $cambios.Add("cuenta $dir quitada"); if (-not $prueba) { $dom.Accounts.DeleteByDBID($a.ID) } }
  }
  foreach ($l in @($ret.listas)) {
    if (-not $l -or @(($ListasJson | ConvertFrom-Json).PSObject.Properties.Name) -contains $l) { continue }
    $dir = "$l@$Dominio"; $dl = $null
    try { $dl = $dom.DistributionLists.ItemByAddress($dir) } catch { }
    if ($dl) { $cambios.Add("lista $dir quitada"); if (-not $prueba) { $dom.DistributionLists.DeleteByDBID($dl.ID) } }
  }
  foreach ($al in @($ret.alias)) {
    if (-not $al -or @(($AliasJson | ConvertFrom-Json).PSObject.Properties.Name) -contains $al) { continue }
    $dir = "$al@$Dominio"; $x = $null
    try { $x = $dom.Aliases.ItemByName($dir) } catch { }
    if ($x) { $cambios.Add("alias $dir quitado"); if (-not $prueba) { $dom.Aliases.DeleteByDBID($x.ID) } }
  }
}

# Los cambios de puertos y certificado se aplican al reiniciar el servidor
if ($reiniciar -and -not $prueba) { $app.Stop(); $app.Start(); $cambios.Add('hMailServer reiniciado') }

if ($cambios.Count) { $Ansible.Changed = $true }
$cambios
