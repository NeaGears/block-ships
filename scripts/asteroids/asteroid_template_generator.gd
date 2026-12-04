
class_name AsteroidTemplateGenerator
extends RefCounted

enum AsteroidShape {
	CLASSIC,
	TORUS,
	TUNNELLED,
	ELONGATED
}

var _base_block_id: StringName
var _valid_ores: Array[Dictionary]
var _cell_size: Vector3 = Vector3.ONE


func setup(
	base_block_id: StringName,
	valid_ores: Array[Dictionary],
	cell_size: Vector3
) -> void:
	_base_block_id = base_block_id
	_valid_ores = valid_ores
	_cell_size = cell_size


func generate_raw_asteroid_data(
	radius: int,
	virtual_dist: float,
	is_hive: bool,
	seed_val: int
) -> Dictionary:
	var shape_rng := RandomNumberGenerator.new()
	shape_rng.seed = seed_val ^ 0x5F3759DF

	var shape_roll := shape_rng.randi_range(0, 99)
	var shape_type: int

	if shape_roll < 70:
		shape_type = AsteroidShape.CLASSIC
	elif shape_roll < 80:
		shape_type = AsteroidShape.TORUS
	elif shape_roll < 90:
		shape_type = AsteroidShape.TUNNELLED
	else:
		shape_type = AsteroidShape.ELONGATED
	var global_stretch := Vector3.ONE

	if shape_type == AsteroidShape.ELONGATED:
		var long_axis := shape_rng.randi_range(0, 2)
		var long_scale := shape_rng.randf_range(2.2, 2.8)
		var short_scale := shape_rng.randf_range(0.55, 0.75)

		global_stretch = Vector3.ONE * short_scale
		global_stretch[long_axis] = long_scale

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val

	var lobe_count := rng.randi_range(2, 3)
	var lobes: Array[Dictionary] = []
	var max_extent := float(radius)

	for l in range(lobe_count):
		var l_radius := float(radius) * (1.0 if l == 0 else rng.randf_range(0.65, 0.9))
		var l_offset := Vector3.ZERO if l == 0 else Vector3(
			rng.randf_range(-0.42, 0.42),
			rng.randf_range(-0.42, 0.42),
			rng.randf_range(-0.42, 0.42)
		) * float(radius)

		var l_stretch := Vector3(
			rng.randf_range(0.8, 1.35),
			rng.randf_range(0.8, 1.35),
			rng.randf_range(0.8, 1.35)
		)

		lobes.append({
			"offset": l_offset,
			"radius": l_radius,
			"stretch": l_stretch
		})

		max_extent = maxf(
			max_extent,
			l_offset.length() + l_radius * 1.35
		)

	var craters: Array[Dictionary] = []
	var crater_count := rng.randi_range(1, 3) if radius >= 8 else 1

	for c in range(crater_count):
		var dir := Vector3(
			rng.randf_range(-1, 1),
			rng.randf_range(-1, 1),
			rng.randf_range(-1, 1)
		).normalized()

		craters.append({
			"center": dir * float(radius) * rng.randf_range(0.95, 1.15),
			"radius": float(radius) * rng.randf_range(0.24, 0.38)
		})

	var tunnel_directions: Array[Vector3] = []
	var tunnel_radius := float(radius) * shape_rng.randf_range(0.16, 0.22)

	if shape_type == AsteroidShape.TUNNELLED:
		var tunnel_count := shape_rng.randi_range(1, 2)

		for i in range(tunnel_count):
			var direction := Vector3(
				shape_rng.randf_range(-1.0, 1.0),
				shape_rng.randf_range(-1.0, 1.0),
				shape_rng.randf_range(-1.0, 1.0)
			).normalized()

			tunnel_directions.append(direction)

	var macro_noise := FastNoiseLite.new()
	macro_noise.seed = seed_val
	macro_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	macro_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	macro_noise.fractal_octaves = 2
	macro_noise.frequency = 0.045

	var shape_noise := FastNoiseLite.new()
	shape_noise.seed = seed_val + 99
	shape_noise.frequency = 0.25

	var cells: Dictionary = {}
	var cavity: Array[Vector3i] = []

	var max_stretch := maxf(
		global_stretch.x,
		maxf(global_stretch.y, global_stretch.z)
	)

	var scan_r := ceili(max_extent * max_stretch * 1.15) + 1
	var noise_shift := float(seed_val % 10000)

	for x in range(-scan_r, scan_r + 1):
		for y in range(-scan_r, scan_r + 1):
			for z in range(-scan_r, scan_r + 1):
				var p := Vector3(x, y, z)

				var shape_p := Vector3(
					p.x / global_stretch.x,
					p.y / global_stretch.y,
					p.z / global_stretch.z
				)

				var min_norm_dist := 999.0

				if shape_type == AsteroidShape.TORUS:
					var radial_dist := Vector2(
						shape_p.x,
						shape_p.z
					).length()

					var major_radius := float(radius) * 0.58
					var minor_radius := float(radius) * 0.30

					min_norm_dist = Vector2(
						radial_dist - major_radius,
						shape_p.y
					).length() / minor_radius
				else:
					for lobe in lobes:
						var rel: Vector3 = shape_p - lobe["offset"]
						var st: Vector3 = lobe["stretch"]

						var scaled := Vector3(
							rel.x / st.x,
							rel.y / st.y,
							rel.z / st.z
						)

						var nd: float = scaled.length() / float(lobe["radius"])

						if nd < min_norm_dist:
							min_norm_dist = nd

				var smooth_hills := macro_noise.get_noise_3d(x, y, z) * 0.22
				var fine_detail := shape_noise.get_noise_3d(x, y, z) * 0.06
				var surface_val := min_norm_dist + smooth_hills + fine_detail

				if surface_val <= 1.0:
					var in_crater := false

					for cr in craters:
						if shape_p.distance_to(cr["center"]) < cr["radius"]:
							in_crater = true
							break

					if in_crater:
						continue

					if shape_type == AsteroidShape.TUNNELLED:
						var in_tunnel := false

						for direction in tunnel_directions:
							if shape_p.cross(direction).length() < tunnel_radius:
								in_tunnel = true
								break

						if in_tunnel:
							continue

					if is_hive and surface_val < 0.42:
						cavity.append(Vector3i(x, y, z))
						continue

					var block_to_place: StringName = _base_block_id

					for ore_entry in _valid_ores:
						var ore: OreData = ore_entry["cfg"]

						if virtual_dist < ore.min_distance:
							continue

						var ore_val: float = ore_entry["noise"].get_noise_3d(
							float(x) + noise_shift,
							float(y),
							float(z)
						)

						var depth_bonus: float = (
							1.0 - clampf(surface_val, 0.0, 1.0)
						) * ore.depth_bonus_weight * 0.35

						var span := maxf(
							ore.optimal_distance - ore.min_distance,
							1.0
						)

						var progress := clampf(
							(virtual_dist - ore.min_distance) / span,
							0.0,
							1.0
						)

						var current_mult := lerpf(
							1.0,
							ore.distance_density_mult,
							progress
						)

						var ore_chance := clampf(
							ore.density * current_mult,
							0.02,
							0.22
						)

						if ore_val + depth_bonus > (0.70 - ore_chance):
							block_to_place = ore_entry["item_id"]
							break

					cells[Vector3i(x, y, z)] = block_to_place

	var chunk_data := VoxelMeshBuilder.build_raw_chunk_buffers(cells,_cell_size)
	var raw_buffers := VoxelMeshBuilder.merge_chunk_buffers(chunk_data)
	var tier := 0 if virtual_dist < 300.0 else (1 if virtual_dist < 900.0 else 2)

	return {
	"cells": cells,
	"cavity": cavity,
	"raw_buffers": raw_buffers,
	"chunk_data": chunk_data,
	"radius": radius,
	"is_hive": is_hive,
	"tier": tier,
	"shape_type": shape_type
}
