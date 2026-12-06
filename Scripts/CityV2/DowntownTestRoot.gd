extends Node3D

## Standalone test harness for CityGen v2 Downtown ONLY (5x5 Downtown cells around gx=9, gz=9).

var grid_data: CityGridData
var cell_builder: CityCellBuilder

func _ready() -> void:
	grid_data = CityGridData.new()
	cell_builder = CityCellBuilder.new()
	cell_builder.ensure_initialized()

	# Build 5x5 Downtown cells (gx 7..11, gz 7..11 -> all District.DOWNTOWN)
	for gx in range(7, 12):
		for gz in range(7, 12):
			var c := grid_data.get_cell(gx, gz)
			if c and c.district == CityGridData.District.DOWNTOWN:
				var node := cell_builder.build_downtown_cell(c, grid_data.cell_to_world_center(gx, gz))
				add_child(node)
