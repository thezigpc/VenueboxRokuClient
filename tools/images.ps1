# Draws the channel's icons and splash screens (src/images). Run again after a branding change.
Add-Type -AssemblyName System.Drawing
$out = Join-Path $PSScriptRoot '..\src\images'
foreach ($i in @(@('icon_fhd', 540, 405), @('icon_hd', 290, 218), @('splash_fhd', 1920, 1080), @('splash_hd', 1280, 720))) {
    $w = $i[1]; $h = $i[2]
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAlias'
    $g.Clear([System.Drawing.ColorTranslator]::FromHtml('#101528'))
    $size = [single]([Math]::Min($w / 7.5, 170))
    $font = New-Object System.Drawing.Font 'Segoe UI', $size, ([System.Drawing.FontStyle]::Bold), ([System.Drawing.GraphicsUnit]::Pixel)
    $fmt = New-Object System.Drawing.StringFormat
    $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
    $brush = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#f2b33d'))
    $g.DrawString('Venuebox', $font, $brush, (New-Object System.Drawing.RectangleF 0, 0, $w, $h), $fmt)
    $bmp.Save((Join-Path $out "$($i[0]).png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}
