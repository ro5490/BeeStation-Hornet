/datum/weather/fog/proc/bank_density(turf/position)
	if(!bank_depth)
		return 1
	if(!isnull(bank_densities[position]))
		return bank_densities[position]
	var/phase = world.time * bank_speed / (1 SECONDS)
	var/wave = 0.65 * sin(position.x * 17 + position.y * 8 - phase) + 0.35 * sin(position.y * 21 - position.x * 5 + phase)
	bank_densities[position] = 1 - bank_depth * (1 + wave) / 2
	return bank_densities[position]

/datum/weather/fog/proc/find_boundary()
	boundary.Cut()
	for(var/level in impacted_z_levels)
		var/list/clear_rooms = list()
		var/clear_count = 0
		var/fog_count = 0
		for(var/area/room as anything in GLOB.areas)
			var/count = length(room.get_turfs_by_zlevel(level))
			if(!count)
				continue
			if(room in impacted_areas)
				fog_count += count
			else if(!istype(room, /area/misc/space) && !is_weather_shelter(room))
				clear_rooms[room] = TRUE
				clear_count += count
		if(!fog_count || !clear_count)
			continue
		var/from_fog = fog_count < clear_count
		var/list/origins = from_fog ? impacted_areas : clear_rooms
		var/list/targets = from_fog ? clear_rooms : impacted_areas
		for(var/area/room as anything in origins)
			for(var/turf/tile as anything in room.get_turfs_by_zlevel(level))
				for(var/direction in GLOB.cardinals)
					var/turf/neighbor = get_step(tile, direction)
					if(!neighbor || !(neighbor.loc in targets))
						continue
					if(from_fog)
						boundary[neighbor] = TRUE
					else
						boundary[tile] = TRUE
						break

/datum/weather/fog/proc/blocks_fog(turf/open/tile, turf/open/other, list/clear_tiles)
	if(clear_tiles[tile])
		return FALSE
	var/has_barrier = FALSE
	for(var/obj/machinery/door/door in tile)
		has_barrier = TRUE
		if(istype(door, /obj/machinery/door/window))
			if(!door.can_atmos_pass(other))
				return TRUE
		else if(door.density)
			return TRUE
	for(var/obj/structure/window/pane in tile)
		has_barrier = TRUE
		if(!pane.can_atmos_pass(other) || (pane.density && (locate(/obj/structure/grille) in tile)))
			return TRUE
	if(!has_barrier)
		clear_tiles[tile] = TRUE
	return FALSE

/datum/weather/fog/proc/can_drift_between(turf/open/tile, turf/open/neighbor, list/clear_tiles)
	return !blocks_fog(tile, neighbor, clear_tiles) && !blocks_fog(neighbor, tile, clear_tiles)

/datum/weather/fog/proc/spread_fog()
	var/list/frontier = list()
	var/list/connected = list()
	var/list/buildup = list()
	var/list/clear_tiles = list()
	for(var/turf/open/tile in boundary)
		if(is_space_or_openspace(tile) || is_weather_shelter(tile.loc))
			continue
		for(var/turf/open/neighbor as anything in tile.atmos_adjacent_turfs)
			if(neighbor.z == tile.z && (neighbor.loc in impacted_areas) && can_drift_between(tile, neighbor, clear_tiles))
				connected[tile] = tile
				frontier += tile
				break

	for(var/depth in 1 to drift_range)
		if(!length(frontier))
			break
		var/list/next_frontier = list()
		for(var/turf/open/tile as anything in frontier)
			var/previous = drift[tile]
			drift[tile] = min(1 - 0.78 * depth / drift_range, previous + 0.2)
			var/turf/inlet = connected[tile]
			buildup[inlet] = max(buildup[inlet], depth - 1 + CEILING(drift[tile] / 0.2, 1))
			if(!previous || depth == drift_range)
				continue
			for(var/turf/open/neighbor as anything in tile.atmos_adjacent_turfs)
				if(connected[neighbor] || neighbor.z != tile.z || is_space_or_openspace(neighbor))
					continue
				if((neighbor.loc in impacted_areas) || is_weather_shelter(neighbor.loc))
					continue
				if(!can_drift_between(tile, neighbor, clear_tiles))
					continue
				connected[neighbor] = connected[tile]
				next_frontier += neighbor
		frontier = next_frontier

	for(var/turf/tile as anything in drift)
		var/turf/inlet = connected[tile]
		if(inlet)
			drift_fade_steps[tile] = max(3, CEILING(buildup[inlet] / 2, 1))
			continue
		fade_mist(tile, drift_fade_steps[tile])

/datum/weather/fog/proc/fade_mist(turf/tile, remaining)
	if(remaining <= 1)
		if(settled)
			settled -= tile
		drift -= tile
		drift_fade_steps -= tile
		return
	var/factor = (remaining - 1) / remaining
	drift[tile] *= factor
	if(settled?[tile])
		settled[tile] *= factor
	drift_fade_steps[tile] = remaining - 1

/datum/weather/fog/proc/coverage(turf/tile)
	if((tile.loc in impacted_areas) && (tile.z in impacted_z_levels))
		return 1
	return drift[tile]
