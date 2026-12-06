$city_files = @("Scripts\CityChunk.gd", "Scripts\CityChunk_Cyberpunk.gd")
$desert_file = "Scripts\DesertChunk.gd"
$player_file = "Scripts\Player.gd"

foreach ($file in $city_files) {
    if (Test-Path $file) {
        $content = Get-Content $file -Raw -Encoding UTF8
        
        $content = $content.Replace("r.scale.x = 1.1", "r.scale.x = 2.2")
        $content = $content.Replace("b.scale.x = 1.1", "b.scale.x = 2.2")
        $content = $content.Replace("left_wall.position = Vector3(-4.5, 0, -0.55)", "left_wall.position = Vector3(-8.5, 0, -0.55)")
        $content = $content.Replace("right_wall.position = Vector3(4.5, 0, -0.55)", "right_wall.position = Vector3(8.5, 0, -0.55)")
        $content = $content.Replace("curb.position = Vector3(side * 4.6, -0.05, 0)", "curb.position = Vector3(side * 8.6, -0.05, 0)")
        $content = $content.Replace("building_left.position = Vector3(-14.5, -0.2, 0)", "building_left.position = Vector3(-18.5, -0.2, 0)")
        $content = $content.Replace("building_right.position = Vector3(14.5, -0.2, 0)", "building_right.position = Vector3(18.5, -0.2, 0)")
        $content = $content.Replace("Vector3(-25.0, -2.0", "Vector3(-29.0, -2.0")
        $content = $content.Replace("Vector3(25.0, -2.0", "Vector3(29.0, -2.0")
        $content = $content.Replace("Vector3(-4.2, -0.2, 0)", "Vector3(-8.2, -0.2, 0)")
        $content = $content.Replace("Vector3(4.2, -0.2, 0)", "Vector3(8.2, -0.2, 0)")
        $content = $content.Replace("Vector3(-3.6, -0.2", "Vector3(-7.2, -0.2")
        $content = $content.Replace("Vector3(3.6, -0.2", "Vector3(7.2, -0.2")
        $content = $content.Replace("Vector3(side * 4.3", "Vector3(side * 8.3")
        $content = $content.Replace("Vector3(-3.8, -0.2", "Vector3(-7.8, -0.2")
        $content = $content.Replace("[-3.2, 0.0, 3.2]", "[-6.4, 0.0, 6.4]")
        $content = $content.Replace("4.2 if randf() > 0.5 else -4.2", "8.2 if randf() > 0.5 else -8.2")
        $content = $content.Replace("3.6 if randf() > 0.5 else -3.6", "7.2 if randf() > 0.5 else -7.2")
        
        Set-Content $file -Value $content -Encoding UTF8
    }
}

if (Test-Path $desert_file) {
    $content = Get-Content $desert_file -Raw -Encoding UTF8
    
    $content = $content.Replace("track_mesh.size = Vector2(10.0, 5.5)", "track_mesh.size = Vector2(20.0, 5.5)")
    $content = $content.Replace("Vector3(side * 5.0, ", "Vector3(side * 10.0, ")
    $content = $content.Replace("Vector3(side * 8.0, ", "Vector3(side * 16.0, ")
    $content = $content.Replace("side * (8.0 + randf() * 15.0)", "side * (16.0 + randf() * 15.0)")
    $content = $content.Replace("Vector3(-3.6, -0.2", "Vector3(-7.2, -0.2")
    $content = $content.Replace("Vector3(3.6, -0.2", "Vector3(7.2, -0.2")
    $content = $content.Replace("[-3.2, 0.0, 3.2]", "[-6.4, 0.0, 6.4]")
    $content = $content.Replace("4.2 if randf() > 0.5 else -4.2", "8.2 if randf() > 0.5 else -8.2")
    $content = $content.Replace("Vector3(side * (5.5 +", "Vector3(side * (10.5 +")
    $content = $content.Replace("Vector3(side * 5.0", "Vector3(side * 10.0")
    
    Set-Content $desert_file -Value $content -Encoding UTF8
}

if (Test-Path $player_file) {
    $content = Get-Content $player_file -Raw -Encoding UTF8
    $content = $content.Replace("lane_speed: float = 10.0", "lane_speed: float = 20.0")
    Set-Content $player_file -Value $content -Encoding UTF8
}

Write-Output "Done."
