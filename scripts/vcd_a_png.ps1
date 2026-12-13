# vcd_a_png.ps1 - Dibuja una ventana de tiempo de un VCD (volcado de XSim) como forma de onda en PNG.
# Uso:
#   powershell -ExecutionPolicy Bypass -File vcd_a_png.ps1 -Vcd alu_ip_tb.vcd -T0 845 -T1 1050 `
#       -Png salida.png -Titulo "texto"
# T0 y T1 en ns. Solo usa .NET (System.Drawing); no necesita Python ni GTKWave.
param(
  [Parameter(Mandatory=$true)][string]$Vcd,
  [Parameter(Mandatory=$true)][double]$T0,
  [Parameter(Mandatory=$true)][double]$T1,
  [Parameter(Mandatory=$true)][string]$Png,
  [string]$Titulo = ""
)
Add-Type -AssemblyName System.Drawing

# ---------- 1. Leer el VCD: id -> nombre/ancho, y lista de cambios por id ----------
$vars = @{}; $cambios = @{}; $escala = 1.0; $t = 0.0
foreach ($linea in [System.IO.File]::ReadLines((Resolve-Path $Vcd))) {
  $l = $linea.Trim()
  if ($l -match '^\$timescale') { continue }
  if ($l -match '^1\s*ps') { $escala = 0.001 }          # timescale 1ps -> ns
  if ($l -match '^\$var\s+\S+\s+(\d+)\s+(\S+)\s+(\S+)') {
    $vars[$matches[2]] = @{ ancho = [int]$matches[1]; nombre = $matches[3] }
    $cambios[$matches[2]] = New-Object System.Collections.ArrayList
    continue
  }
  if ($l -match '^#(\d+)') { $t = [double]$matches[1] * $escala; continue }
  if ($l -match '^b(\S+)\s+(\S+)$') { if ($cambios.ContainsKey($matches[2])) { [void]$cambios[$matches[2]].Add(@($t, $matches[1])) }; continue }
  if ($l -match '^([01xXzZuU])(\S+)$') { if ($cambios.ContainsKey($matches[2])) { [void]$cambios[$matches[2]].Add(@($t, $matches[1])) } }
}
if (-not (Select-String -Path $Vcd -Pattern '\$timescale' -Quiet)) { }
$porNombre = @{}; foreach ($id in $vars.Keys) { $porNombre[$vars[$id].nombre] = $id }

function A-Hex([string]$bits, [int]$ancho) {
  if ($bits -match '[^01]') { return 'U' }
  $bits = $bits.PadLeft($ancho, '0')
  $nhex = [math]::Ceiling($ancho / 4); $bits = $bits.PadLeft($nhex * 4, '0')
  $s = ''
  for ($i = 0; $i -lt $nhex; $i++) { $s += '{0:X}' -f [Convert]::ToInt32($bits.Substring($i * 4, 4), 2) }
  return $s
}
# Valor de una señal en el instante t (último cambio <= t)
function Valor($id, [double]$tt) {
  $v = 'x'
  foreach ($c in $cambios[$id]) { if ($c[0] -le $tt) { $v = $c[1] } else { break } }
  return $v
}

# ---------- 2. Filas a dibujar ----------
$filas = @(
  @('clk','clk'), @('aresetn','aresetn'),
  @('-','Escritura: canales AW, W, B'),
  @('awaddr','awaddr'), @('awvalid','awvalid'), @('awready','awready'),
  @('wdata','wdata'), @('wvalid','wvalid'), @('wready','wready'),
  @('bvalid','bvalid'), @('bready','bready'),
  @('-','Lectura: canales AR, R'),
  @('araddr','araddr'), @('arvalid','arvalid'), @('arready','arready'),
  @('rdata','rdata'), @('rvalid','rvalid'), @('rready','rready'),
  @('-','Dentro del IP'),
  @('slv_reg0','slv_reg0 (A)'), @('slv_reg1','slv_reg1 (B)'), @('alu_OP','alu_OP'),
  @('alu_Y','alu_Y'), @('alu_flags','alu_flags (NZCV)')
)

# ---------- 3. Geometría ----------
$izq = 170; $der = 30; $arriba = 80; $alto = 26; $amp = 16
$ancho = 1700
$filasPix = $arriba + $filas.Count * $alto + 40
$bmp = New-Object System.Drawing.Bitmap $ancho, $filasPix
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'ClearTypeGridFit'
$g.Clear([System.Drawing.Color]::White)
$fTxt = New-Object System.Drawing.Font 'Consolas', 9
$fLbl = New-Object System.Drawing.Font 'Consolas', 10
$fTit = New-Object System.Drawing.Font 'Segoe UI', 12, ([System.Drawing.FontStyle]::Bold)
$fSec = New-Object System.Drawing.Font 'Segoe UI', 9, ([System.Drawing.FontStyle]::Bold)
$negro = [System.Drawing.Brushes]::Black
$pVerde = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(0,128,0)), 1.6
$pAzul  = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(0,70,160)), 1.4
$pRojo  = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(200,0,0)), 1.4
$pGrilla = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(225,225,225)), 1
$fondoBus = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(232,240,252))
function X([double]$tt) { return $izq + ($tt - $T0) / ($T1 - $T0) * ($ancho - $izq - $der) }

$g.DrawString($Titulo, $fTit, $negro, 10, 8)

# Grilla y eje de tiempo: una línea por ciclo (10 ns)
for ($tt = [math]::Ceiling($T0 / 10) * 10; $tt -le $T1; $tt += 10) {
  $x = X $tt
  $g.DrawLine($pGrilla, $x, $arriba - 8, $x, $filasPix - 30)
  if ((($tt / 10) % 2) -eq 0) { $g.DrawString("$tt ns", $fTxt, $negro, $x - 18, $filasPix - 26) }
}

# Marcas de transacción arriba: cuándo empieza cada escritura y cada lectura
$idAwv = $porNombre['awvalid']; $idAwa = $porNombre['awaddr']; $idWd = $porNombre['wdata']
$idArv = $porNombre['arvalid']; $idAra = $porNombre['araddr']
$nombresReg = @{ '0'='A'; '4'='B'; '8'='OP/flags'; 'C'='Y' }
foreach ($par in @(@($idAwv, 'W'), @($idArv, 'R'))) {
  $ant = '0'
  foreach ($c in $cambios[$par[0]]) {
    if ($c[0] -ge $T0 -and $c[0] -le $T1 -and $c[1] -eq '1' -and $ant -ne '1') {
      if ($par[1] -eq 'W') {
        $dir = A-Hex (Valor $idAwa $c[0]) 4; $dat = A-Hex (Valor $idWd $c[0]) 32
        $txt = "escribe 0x0$dir ($($nombresReg[$dir])) = $dat"
      } else {
        $dir = A-Hex (Valor $idAra $c[0]) 4
        $txt = "lee 0x0$dir ($($nombresReg[$dir]))"
      }
      $g.DrawString($txt, $fTxt, [System.Drawing.Brushes]::DarkRed, (X $c[0]), 44)
      $g.DrawLine($pRojo, (X $c[0]), 58, (X $c[0]), $arriba - 4)
    }
    $ant = $c[1]
  }
}

# ---------- 4. Señales ----------
$y = $arriba
foreach ($f in $filas) {
  if ($f[0] -eq '-') {
    $g.DrawString($f[1], $fSec, [System.Drawing.Brushes]::DimGray, 6, $y + 6)
    $y += $alto; continue
  }
  $id = $porNombre[$f[0]]
  $g.DrawString($f[1], $fLbl, $negro, 6, $y + 6)
  $w = $vars[$id].ancho
  # Tramos: (t_ini, t_fin, valor) dentro de la ventana
  $tramos = @(); $vIni = Valor $id $T0; $tIni = $T0
  foreach ($c in $cambios[$id]) {
    if ($c[0] -gt $T0 -and $c[0] -lt $T1) { $tramos += ,@($tIni, $c[0], $vIni); $tIni = $c[0]; $vIni = $c[1] }
  }
  $tramos += ,@($tIni, $T1, $vIni)
  $yAlto = $y + 4; $yBajo = $y + 4 + $amp; $yMed = $y + 4 + $amp / 2
  if ($w -eq 1) {
    $yAnt = $null
    foreach ($tr in $tramos) {
      $x0 = X $tr[0]; $x1 = X $tr[1]
      if ($tr[2] -eq '1') { $yy = $yAlto } elseif ($tr[2] -eq '0') { $yy = $yBajo } else { $yy = $yMed }
      $pen = if ($tr[2] -match '[01]') { $pVerde } else { $pRojo }
      if ($yAnt -ne $null -and $yAnt -ne $yy) { $g.DrawLine($pen, $x0, $yAnt, $x0, $yy) }
      $g.DrawLine($pen, $x0, $yy, $x1, $yy); $yAnt = $yy
    }
  } else {
    foreach ($tr in $tramos) {
      $x0 = X $tr[0]; $x1 = X $tr[1]; $d = [math]::Min(3, ($x1 - $x0) / 2)
      $pts = @(
        (New-Object System.Drawing.PointF ($x0), $yMed),
        (New-Object System.Drawing.PointF ($x0 + $d), $yAlto),
        (New-Object System.Drawing.PointF ($x1 - $d), $yAlto),
        (New-Object System.Drawing.PointF ($x1), $yMed),
        (New-Object System.Drawing.PointF ($x1 - $d), $yBajo),
        (New-Object System.Drawing.PointF ($x0 + $d), $yBajo))
      $g.FillPolygon($fondoBus, $pts); $g.DrawPolygon($pAzul, $pts)
      $hex = A-Hex $tr[2] $w
      $tam = $g.MeasureString($hex, $fTxt)
      if ($tam.Width -lt ($x1 - $x0 - 4)) { $g.DrawString($hex, $fTxt, $negro, ($x0 + $x1 - $tam.Width) / 2, $yMed - $tam.Height / 2) }
    }
  }
  $y += $alto
}

$g.DrawString("Generado desde el VCD de XSim 2018.1 (alu_ip_tb). Grilla: 1 ciclo = 10 ns (100 MHz).", $fTxt, [System.Drawing.Brushes]::Gray, 10, 26)
$bmp.Save($Png, [System.Drawing.Imaging.ImageFormat]::Png)
"PNG: $Png"
