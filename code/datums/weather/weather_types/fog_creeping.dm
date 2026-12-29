#define CREEPING_FOG_FADE_STEPS ((1 MINUTES) / CREEPING_FOG_STEP)
#define CREEPING_FOG_THRESHOLD 0.5
#define CREEPING_FOG_BUILDUP 0.2
#define CREEPING_MIST_BUILDUP 0.1
#define CREEPING_MIST_FADE_STEPS ((90 SECONDS) / CREEPING_FOG_STEP)
#define CREEPING_TRANSIENT_FADE_STEPS ((16 SECONDS) / CREEPING_FOG_STEP)
#define FOG_ROOM_SEALED -1
#define FOG_ROOM_UNSUPPLIED 0
#define FOG_ROOM_SUPPLIED 1

/datum/weather/fog/creeping
	name = "creeping fog"
	desc = "Mist seeps out of a vent, filling rooms and creeping through open doors."
	weather_flags = WEATHER_INDOORS | WEATHER_ENDLESS
	floor_mist_tint = "#94b9d1"
	telegraph_duration = WEATHER_ADMIN_WINDUP
	telegraph_message = span_notice("A vent rattles nearby. You hear a faint hiss from the ductwork.")
	weather_message = span_warning("The mist thickens as it rolls across the floor.")
	weather_duration_lower = 0
	weather_duration_upper = 0
	var/list/sources = list()
	var/list/notified_sources = list()
	var/list/sealed_levels = list()
	var/list/suspected_areas = list()
	var/list/advisory_due = list()
	var/list/hint_due = list()
	var/next_settle = 0

/datum/weather/fog/creeping/black
	name = "black creeping fog"
	desc = "Dense black mist seeps from a vent and swallows nearly all light as it fills each room."
	weather_message = span_warning("The black mist thickens, swallowing the light.")
	fog_state = "heavy"
	mist_strength = 1
	identification_limit = 2
	bank_depth = 0.02
	tint = "#303745"
	floor_mist_tint = "#080e17"
	light_absorption = 0.85

/datum/weather/fog/creeping/proc/source_sector(turf/origin)
	var/turf/center = SSmapping.get_station_center(origin.z)
	var/dx = origin.x - center.x
	var/dy = origin.y - center.y
	var/station = is_station_level(origin.z)
	if(max(abs(dx), abs(dy)) <= 10)
		return station ? "near the centre of the station" : "near the centre of the mining sector"
	if(abs(dx) > abs(dy))
		if(station)
			return dx < 0 ? "on the port side of the station" : "on the starboard side of the station"
		return dx < 0 ? "in the western mining sector" : "in the eastern mining sector"
	if(station)
		return dy < 0 ? "in the aft section of the station" : "in the fore section of the station"
	return dy < 0 ? "in the southern mining sector" : "in the northern mining sector"

/datum/weather/fog/creeping/add_advisory_lines(list/advisory_lines, z_level)
	for(var/turf/origin as anything in sources)
		if(origin.z != z_level)
			continue
		advisory_lines += "Atmospherics has detected a fault in an air supply vent [source_sector(origin)]."
		advisory_lines += "Keep doors closed and report leaking vents to Engineering."
		return

/datum/weather/fog/creeping/proc/record_spread(turf/tile)
	var/key = "[tile.z]"
	var/list/names = suspected_areas[key]
	if(!names || sealed_levels[key])
		return
	if(length(names) < 3)
		names |= get_area_name(tile, TRUE)
	if(length(names) < 3 || advisory_due[key] || world.time < hint_due[key])
		return
	suspected_areas -= key
	hint_due -= key
	var/locations = english_list(shuffle(names), and_text = " or ")
	announce_vent_update(tile.z, "Atmospheric sensors have narrowed down the faulty vent's location to [locations].")

/datum/weather/fog/creeping/proc/announce_vent_update(level, message)
	if(!announce_weather)
		return
	var/title = weather_advisory_title(level, type)
	if(title)
		priority_announce(
			text = message,
			title = title,
			players = SSweather.get_weather_recipients(list(level)),
			has_important_message = TRUE,
		)

/datum/weather/fog/creeping/setup_weather_areas()
	var/static/list/preferred = list(
		/area/station/hallway/secondary/exit/departure_lounge,
		/area/station/hallway/secondary/entry,
		/area/station/command/bridge,
		/area/station/commons/dorms,
		/area/station/service/library,
		/area/station/service/chapel,
		/area/station/service/bar,
		/area/station/medical/morgue,
	)
	settled = list()
	mist_bounds = list()
	var/list/exposure = list()
	var/list/clear_tiles = list()
	var/list/vents = SSmachines.get_machines_by_type_and_subtypes(/obj/machinery/atmospherics/components/unary/vent_pump)
	var/list/levels = impacted_z_levels
	for(var/level in levels.Copy())
		var/list/rooms = list()
		var/list/favorites = list()
		for(var/obj/machinery/atmospherics/components/unary/vent_pump/vent as anything in vents)
			if(vent.z != level || !usable_vent(vent))
				continue
			var/area/room = get_area(vent)
			if(room.outdoors || (!istype(room, area_type) && !istype(room, /area/paradise)))
				continue
			if(!rooms[room])
				rooms[room] = list()
				if(room.type in preferred)
					favorites += room
			rooms[room] += vent
		while(length(rooms))
			var/area/origin = length(favorites) ? pick(favorites) : pick(rooms)
			var/list/candidates = rooms[origin]
			var/obj/machinery/atmospherics/components/unary/vent_pump/chosen = pick_n_take(candidates)
			if(!trace_air_path(chosen.loc, exposure, clear_tiles))
				sources[chosen.loc] = WEAKREF(chosen)
				impacted_areas |= origin
				break
			if(!length(candidates))
				rooms -= origin
				favorites -= origin
		if(!length(rooms))
			levels -= level

/datum/weather/fog/creeping/proc/usable_vent(obj/machinery/atmospherics/components/unary/vent_pump/vent)
	if(!vent || !vent.on || !vent.is_operational || vent.welded)
		return FALSE
	return (vent.pump_direction & ATMOS_DIRECTION_RELEASING) && istype(vent.loc, /turf/open/floor)

/datum/weather/fog/creeping/generate_cached_weather_sprites()
	return

/datum/weather/fog/creeping/proc/source_vent(turf/origin)
	var/datum/weakref/source = sources[origin]
	return source.resolve()

/datum/weather/fog/creeping/telegraph()
	if(stage == STARTUP_STAGE || !length(sources))
		return
	. = ..()
	for(var/turf/origin as anything in sources)
		var/obj/machinery/atmospherics/components/unary/vent_pump/vent = source_vent(origin)
		if(vent)
			RegisterSignal(vent, COMSIG_ATOM_UPDATE_ICON, PROC_REF(on_source_update))

/datum/weather/fog/creeping/proc/on_source_update(obj/machinery/atmospherics/components/unary/vent_pump/vent)
	SIGNAL_HANDLER
	if(vent.welded && sources[vent.loc] == WEAKREF(vent))
		seal_source(vent.z)

/datum/weather/fog/creeping/proc/seal_source(level, lost = FALSE)
	var/key = "[level]"
	if(sealed_levels[key])
		return
	sealed_levels[key] = TRUE
	advisory_due -= key
	hint_due -= key
	suspected_areas -= key
	var/status = lost ? "disconnected" : "located and sealed"
	announce_vent_update(level, "The faulty supply vent has been [status]. Remaining fog will gradually clear.")

/datum/weather/fog/creeping/can_get_alert(mob/player)
	var/turf/location = get_turf(player)
	if(!location || sealed_levels["[location.z]"])
		return FALSE
	for(var/turf/origin as anything in sources)
		if(origin.z == location.z && get_dist(origin, location) <= 7)
			return origin.loc == location.loc || (player in hearers(7, origin))
	return FALSE

/datum/weather/fog/creeping/find_boundary()
	for(var/turf/tile as anything in sources)
		boundary[tile] = TRUE

/datum/weather/fog/creeping/proc/room_supply(turf/open/floor/origin, list/supply, list/clear_tiles)
	if(!istype(origin))
		return FOG_ROOM_UNSUPPLIED
	if(!isnull(supply[origin]))
		return supply[origin]
	var/area/region = origin.loc
	supply[origin] = FOG_ROOM_UNSUPPLIED
	if(!length(region.air_vents) || (locate(/obj/machinery/door/airlock) in origin))
		return FOG_ROOM_UNSUPPLIED
	var/list/room = list(origin)
	var/has_vents = FALSE
	var/all_welded = TRUE
	var/active = FALSE
	for(var/i = 1, i <= length(room), i++)
		var/turf/open/floor/tile = room[i]
		for(var/obj/machinery/atmospherics/components/unary/vent_pump/vent in tile)
			has_vents = TRUE
			if(!vent.welded)
				all_welded = FALSE
				if(usable_vent(vent))
					active = TRUE
		for(var/turf/open/floor/neighbor in tile.atmos_adjacent_turfs)
			if(neighbor.z != origin.z || neighbor.loc != region || !isnull(supply[neighbor]))
				continue
			if((locate(/obj/machinery/door/airlock) in neighbor) || !can_drift_between(tile, neighbor, clear_tiles))
				continue
			supply[neighbor] = FOG_ROOM_UNSUPPLIED
			room += neighbor
	var/status = active ? FOG_ROOM_SUPPLIED : FOG_ROOM_UNSUPPLIED
	if(has_vents && all_welded)
		status = FOG_ROOM_SEALED
	for(var/turf/tile as anything in room)
		supply[tile] = status
	return status

/datum/weather/fog/creeping/proc/sealed_room(turf/tile, list/supply = list(), list/clear_tiles = list())
	return sealed_levels["[tile.z]"] || room_supply(tile, supply, clear_tiles) == FOG_ROOM_SEALED

/datum/weather/fog/creeping/proc/trace_air_path(turf/open/origin, list/results, list/clear_tiles, list/supply = null)
	var/seeking_supply = !isnull(supply)
	if(!istype(origin))
		return !seeking_supply
	if(!isnull(results[origin]))
		return results[origin]
	var/list/visited = list(origin)
	results[origin] = FALSE
	var/found = FALSE
	for(var/i = 1, i <= length(visited), i++)
		var/turf/open/tile = visited[i]
		if(seeking_supply)
			if(settled[tile] && room_supply(tile, supply, clear_tiles) == FOG_ROOM_SUPPLIED)
				found = TRUE
				break
		else
			if(isspaceturf(tile) || !tile.air || tile.air.return_pressure() < HAZARD_LOW_PRESSURE)
				found = TRUE
				break
			if(tile.planetary_atmos)
				continue
		for(var/turf/open/neighbor as anything in tile.atmos_adjacent_turfs)
			if(neighbor.z != origin.z || (!isnull(results[neighbor]) && !results[neighbor]))
				continue
			if(seeking_supply)
				if(!drift[neighbor] || !istype(neighbor, /turf/open/floor))
					continue
				if((settled[neighbor] && drift_fade_steps[neighbor]) || sealed_room(neighbor, supply, clear_tiles))
					continue
			if((!clear_tiles[tile] || !clear_tiles[neighbor]) && !can_drift_between(tile, neighbor, clear_tiles))
				continue
			if(results[neighbor])
				found = TRUE
				break
			results[neighbor] = FALSE
			visited += neighbor
		if(found)
			break
	if(found)
		for(var/turf/tile as anything in visited)
			results[tile] = TRUE
	return found

/datum/weather/fog/creeping/proc/reclaim_rooms(list/exposure, list/clear_tiles, list/supply)
	var/list/supported = list()
	for(var/turf/tile as anything in settled)
		var/fed = FALSE
		if(!sealed_room(tile, supply, clear_tiles) && !trace_air_path(tile, exposure, clear_tiles))
			if(istype(tile.loc, /area/station/maintenance))
				fed = trace_air_path(tile, supported, clear_tiles, supply)
			else
				fed = room_supply(tile, supply, clear_tiles) == FOG_ROOM_SUPPLIED
		if(fed)
			if(drift_fade_steps[tile])
				drift_fade_steps -= tile
				boundary[tile] = TRUE
			if(settled[tile] < 1)
				settled[tile] = min(1, settled[tile] + CREEPING_FOG_BUILDUP)
				drift[tile] = min(1, drift[tile] + CREEPING_FOG_BUILDUP)
			continue
		if(drift_fade_steps[tile])
			continue
		drift_fade_steps[tile] = CREEPING_FOG_FADE_STEPS
		if(boundary[tile] && !sources[tile])
			boundary -= tile
		for(var/direction in GLOB.cardinals)
			var/turf/neighbor = get_step(tile, direction)
			if(settled[neighbor] && !drift_fade_steps[neighbor])
				boundary[neighbor] = TRUE

/datum/weather/fog/creeping/coverage(turf/tile)
	if(settled[tile] || !length(settled) || !tile)
		return settled[tile]
	var/amount = 0
	var/barrier = isclosedturf(tile)
	if(!barrier)
		for(var/obj/fixture in tile)
			if(istype(fixture, /obj/machinery/door) || istype(fixture, /obj/structure/window) || istype(fixture, /obj/structure/grille))
				barrier = TRUE
				break
			if(fixture.can_atmos_pass == ATMOS_PASS_NO || (fixture.can_atmos_pass == ATMOS_PASS_DENSITY && fixture.density))
				barrier = TRUE
				break
	if(barrier)
		for(var/direction in (isclosedturf(tile) ? GLOB.alldirs : GLOB.cardinals))
			amount = max(amount, settled[get_step(tile, direction)])
			if(amount == 1)
				break
	return amount

/datum/weather/fog/creeping/spread_fog()
	if(stage != STARTUP_STAGE && stage != MAIN_STAGE)
		return
	next_spread = world.time + CREEPING_FOG_STEP
	advance_mist()
	mist_bounds.Cut()
	for(var/turf/tile as anything in drift)
		var/key = "[tile.z]"
		var/list/chunks = mist_bounds[key]
		if(!chunks)
			chunks = list()
			mist_bounds[key] = chunks
		var/chunk = "[FLOOR(tile.x, FOG_CHUNK_SIZE)],[FLOOR(tile.y, FOG_CHUNK_SIZE)]"
		var/list/bounds = chunks[chunk]
		if(!bounds)
			chunks[chunk] = list(tile.x, tile.y, tile.x, tile.y)
			continue
		bounds[1] = min(bounds[1], tile.x)
		bounds[2] = min(bounds[2], tile.y)
		bounds[3] = max(bounds[3], tile.x)
		bounds[4] = max(bounds[4], tile.y)
	if(length(sealed_levels))
		var/list/levels = impacted_z_levels
		for(var/level in levels.Copy())
			if(sealed_levels["[level]"] && !mist_bounds["[level]"])
				levels -= level

/datum/weather/fog/creeping/proc/mist_can_enter(turf/open/floor/from_tile, turf/open/floor/neighbor, list/connected, list/supply, list/clear_tiles)
	if(neighbor.z != from_tile.z || settled[neighbor] || connected[neighbor])
		return FALSE
	return can_drift_between(from_tile, neighbor, clear_tiles) && !sealed_room(neighbor, supply, clear_tiles)

/datum/weather/fog/creeping/proc/advance_mist()
	var/list/connected = list()
	var/list/clear_tiles = list()
	var/list/exposure = list()
	var/list/supply = list()
	for(var/turf/origin as anything in sources)
		if(sealed_levels["[origin.z]"])
			continue
		var/obj/machinery/atmospherics/components/unary/vent_pump/vent = source_vent(origin)
		if(!vent || vent.loc != origin)
			seal_source(origin.z, TRUE)
		else if(vent.welded)
			seal_source(origin.z)
		else
			var/key = "[origin.z]"
			if(advisory_due[key] && world.time >= advisory_due[key])
				broadcast_weather_advisory(list(origin.z))
				advisory_due -= key
			if(length(suspected_areas[key]) >= 3)
				record_spread(origin)
			if(!settled[origin] && usable_vent(vent))
				connected[origin] = TRUE
	reclaim_rooms(exposure, clear_tiles, supply)
	for(var/turf/open/floor/edge in boundary)
		if(!settled[edge] || drift_fade_steps[edge])
			continue
		var/enclosed = TRUE
		for(var/direction in GLOB.cardinals)
			var/turf/open/floor/neighbor = get_step(edge, direction)
			if(settled[neighbor] && neighbor.loc == edge.loc && !drift_fade_steps[neighbor])
				continue
			enclosed = FALSE
			if(!istype(neighbor) || !edge.atmos_adjacent_turfs?[neighbor])
				continue
			if(mist_can_enter(edge, neighbor, connected, supply, clear_tiles))
				connected[neighbor] = TRUE
		if(enclosed && !sources[edge])
			boundary -= edge

	for(var/turf/tile as anything in connected)
		if(trace_air_path(tile, exposure, clear_tiles))
			connected -= tile
			continue
		if(sources[tile] && !notified_sources[tile])
			notified_sources[tile] = TRUE
			if(announce_weather && weather_advisory_title(tile.z, type))
				advisory_due["[tile.z]"] = world.time + 30 SECONDS
				hint_due["[tile.z]"] = world.time + 5 MINUTES
				suspected_areas["[tile.z]"] = list(get_area_name(tile, TRUE))
			notify_ghosts(
				"[capitalize(name)] is spilling from a vent in [html_encode(get_area_name(tile, TRUE))] (Z-level [tile.z]).",
				source = tile,
				header = capitalize(name),
				notify_flags = NOTIFY_CATEGORY_NOFLASH,
			)
	for(var/i = 1, i <= length(connected), i++)
		var/turf/open/floor/tile = connected[i]
		if(drift[tile] < 2 * CREEPING_MIST_BUILDUP && (!drift[tile] || !(locate(/obj/machinery/door/airlock) in tile)))
			continue
		for(var/turf/open/floor/neighbor in tile.atmos_adjacent_turfs)
			if(mist_can_enter(tile, neighbor, connected, supply, clear_tiles))
				connected[neighbor] = TRUE

	update_mist_levels(connected, supply, clear_tiles)
	if(length(sources) && length(sealed_levels) == length(sources) && !length(drift))
		stop_admin_weather()
		return
	if(stage == STARTUP_STAGE || world.time < next_settle)
		return
	next_settle = world.time + 3 * CREEPING_FOG_STEP
	var/list/checked = list()
	for(var/turf/open/floor/tile as anything in connected)
		if(checked[tile] || drift[tile] < 0.6)
			continue
		if(istype(tile.loc, /area/station/maintenance) || room_supply(tile, supply, clear_tiles) == FOG_ROOM_SUPPLIED)
			try_settle(tile, connected, checked, clear_tiles, supply)

/datum/weather/fog/creeping/proc/update_mist_levels(list/connected, list/supply, list/clear_tiles)
	for(var/turf/tile as anything in drift_fade_steps)
		if(connected[tile])
			continue
		var/remaining = drift_fade_steps[tile]
		if(!settled[tile])
			if(sealed_room(tile, supply, clear_tiles))
				remaining = min(remaining, CREEPING_FOG_FADE_STEPS)
			else if(!istype(tile.loc, /area/station/maintenance) && room_supply(tile, supply, clear_tiles) == FOG_ROOM_UNSUPPLIED)
				remaining = min(remaining, CREEPING_TRANSIENT_FADE_STEPS)
		fade_mist(tile, istype(tile, /turf/open/floor) ? remaining : 0)
	for(var/turf/tile as anything in connected)
		drift[tile] = min(1, drift[tile] + CREEPING_MIST_BUILDUP)
		drift_fade_steps[tile] = CREEPING_MIST_FADE_STEPS

/datum/weather/fog/creeping/proc/try_settle(turf/open/floor/origin, list/connected, list/checked, list/clear_tiles, list/supply)
	var/maintenance = istype(origin.loc, /area/station/maintenance)
	var/list/room = list(origin)
	checked[origin] = TRUE
	var/amount = 0
	for(var/i = 1, i <= length(room), i++)
		var/turf/open/floor/tile = room[i]
		if(connected[tile])
			amount += drift[tile]
		for(var/turf/open/floor/neighbor in tile.atmos_adjacent_turfs)
			if(neighbor.z != origin.z || neighbor.loc != origin.loc || checked[neighbor] || settled[neighbor] || (!maintenance && supply[neighbor] != FOG_ROOM_SUPPLIED))
				continue
			if(can_drift_between(tile, neighbor, clear_tiles))
				checked[neighbor] = TRUE
				room += neighbor
	if(amount < length(room) * CREEPING_FOG_THRESHOLD)
		return
	record_spread(origin)
	for(var/turf/tile as anything in room)
		settled[tile] = 0.05
		drift[tile] = max(drift[tile], CREEPING_FOG_BUILDUP)
		drift_fade_steps -= tile
		boundary[tile] = TRUE

/datum/weather/fog/creeping/stop_fog()
	for(var/turf/origin as anything in sources)
		var/obj/machinery/atmospherics/components/unary/vent_pump/vent = source_vent(origin)
		if(vent)
			UnregisterSignal(vent, COMSIG_ATOM_UPDATE_ICON)
	sources.Cut()
	notified_sources.Cut()
	sealed_levels.Cut()
	suspected_areas.Cut()
	advisory_due.Cut()
	hint_due.Cut()
	mist_bounds.Cut()
	settled.Cut()
	return ..()

#undef CREEPING_FOG_FADE_STEPS
#undef CREEPING_FOG_THRESHOLD
#undef CREEPING_FOG_BUILDUP
#undef CREEPING_MIST_BUILDUP
#undef CREEPING_MIST_FADE_STEPS
#undef CREEPING_TRANSIENT_FADE_STEPS
#undef FOG_ROOM_SEALED
#undef FOG_ROOM_UNSUPPLIED
#undef FOG_ROOM_SUPPLIED
