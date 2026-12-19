$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$sharp = [Drawing.Image]::FromFile($env:BLUR_INPUT)
$soft = [Drawing.Image]::FromFile($env:BLUR_OUTPUT)
$frame = [Drawing.Bitmap]::new($sharp.Width,$sharp.Height,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
$g = [Drawing.Graphics]::FromImage($frame)
$rect = [Drawing.Rectangle]::new(0,0,$sharp.Width,$sharp.Height)
$matrix = [Drawing.Imaging.ColorMatrix]::new()
$attributes = [Drawing.Imaging.ImageAttributes]::new()
$jpeg = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
$options = [Drawing.Imaging.EncoderParameters]::new(1)
$options.Param[0] = [Drawing.Imaging.EncoderParameter]::new([Drawing.Imaging.Encoder]::Quality,[long]94)
for ($i=1; $i -lt [int]$env:BLUR_STEPS; $i++) {
    $t = $i / [double]$env:BLUR_STEPS
    $matrix.Matrix33 = $t*$t*(3-2*$t)
    $attributes.SetColorMatrix($matrix)
    $g.DrawImageUnscaled($sharp,0,0)
    $g.DrawImage($soft,$rect,0,0,$sharp.Width,$sharp.Height,[Drawing.GraphicsUnit]::Pixel,$attributes)
    $frame.Save((Join-Path $env:BLUR_DIR "$i.jpg"),$jpeg,$options)
}
$options.Dispose()
$attributes.Dispose()
$g.Dispose()
$frame.Dispose()
$soft.Dispose()
$sharp.Dispose()
