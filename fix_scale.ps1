$city_files = @("Scripts\CityChunk.gd", "Scripts\CityChunk_Cyberpunk.gd")

foreach ($file in $city_files) {
    if (Test-Path $file) {
        $content = Get-Content $file -Raw -Encoding UTF8
        
        $content = $content.Replace("r.scale.x = 2.2", "r.scale.x = 1.1")
        $content = $content.Replace("r.scale.z = 8.0", "r.scale.z = 16.0")
        $content = $content.Replace("b.scale.x = 2.2", "b.scale.x = 1.1")
        $content = $content.Replace("b.scale.z = 8.0", "b.scale.z = 16.0")
        
        Set-Content $file -Value $content -Encoding UTF8
    }
}

Write-Output "Done."
