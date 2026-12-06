Add-Type -AssemblyName System.Drawing
$imagePath = ".\Assets\UI\desert_city_thumb.png"
$fixedPath = ".\Assets\UI\desert_city_thumb_fixed.png"
$img = [System.Drawing.Image]::FromFile($imagePath)
$bmp = new-object System.Drawing.Bitmap($img)
$bmp.Save($fixedPath, [System.Drawing.Imaging.ImageFormat]::Png)
$img.Dispose()
$bmp.Dispose()
Remove-Item $imagePath -Force
Rename-Item $fixedPath "desert_city_thumb.png"
