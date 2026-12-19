$ErrorActionPreference = 'Stop'
$cultureName=if ($env:BLUR_LANGUAGE -eq 'ru') {'ru-RU'} else {'en-US'}
[Threading.Thread]::CurrentThread.CurrentUICulture=[Globalization.CultureInfo]::GetCultureInfo($cultureName)
trap {
    if ($env:BLUR_PREPARE_ERROR) {
        try {[IO.File]::WriteAllText($env:BLUR_PREPARE_ERROR,$_.Exception.Message)} catch {}
    }
    exit 1
}
Add-Type -AssemblyName System.Drawing
$image=[Drawing.Image]::FromFile($env:BLUR_INPUT)
$out=[Drawing.Bitmap]::new($image.Width,$image.Height,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
$g=[Drawing.Graphics]::FromImage($out)
# Map source pixels explicitly. Image DPI is print metadata.
$g.PageUnit=[Drawing.GraphicsUnit]::Pixel
$dest=[Drawing.Rectangle]::new(0,0,$out.Width,$out.Height)
$g.DrawImage($image,$dest,0,0,$image.Width,$image.Height,[Drawing.GraphicsUnit]::Pixel)
$g.Dispose()
$out.Save($env:BLUR_OUTPUT,[Drawing.Imaging.ImageFormat]::Bmp)
if ($env:BLUR_SMALL) {
    $scale=[Math]::Min(1.0,960.0/[Math]::Max($out.Width,$out.Height))
    $small=[Drawing.Bitmap]::new([Math]::Max(1,[int]($out.Width*$scale)),[Math]::Max(1,[int]($out.Height*$scale)),[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $graphics=[Drawing.Graphics]::FromImage($small)
    $graphics.InterpolationMode="HighQualityBicubic"
    $graphics.PageUnit=[Drawing.GraphicsUnit]::Pixel
    $dest=[Drawing.Rectangle]::new(0,0,$small.Width,$small.Height)
    $graphics.DrawImage($out,$dest,0,0,$out.Width,$out.Height,[Drawing.GraphicsUnit]::Pixel)
    $graphics.Dispose()
    $small.Save($env:BLUR_SMALL,[Drawing.Imaging.ImageFormat]::Bmp)
    $small.Dispose()
}
$out.Dispose()
$image.Dispose()
