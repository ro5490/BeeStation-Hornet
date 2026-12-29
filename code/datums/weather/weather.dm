/**
 * Causes weather to occur on a z level in certain area types
 *
 * The effects of weather occur across an entire z-level. For instance, lavaland has periodic ash storms that scorch most unprotected creatures.
 * Weather always occurs on different z levels at different times, regardless of weather type.
 * Can have custom durations, targets, and can automatically protect indoor areas.
 */

/datum/weather
	/// name of weather
	var/name = "space wind"
	/// description of weather
	var/desc = "Heavy gusts of wind blanket the area, periodically knocking down anyone caught in the open."
	/// The message displayed in chat to foreshadow the weather's beginning
	var/telegraph_message = span_warning("The wind begins to pick up.")
	/// How long from the beginning of the telegraph until the weather begins
	var/telegraph_duration = 30 SECONDS
	/// The sound file played to everyone on an affected z-level
	var/telegraph_sound
	/// The overlay applied to all tiles on the z-level
	var/telegraph_overlay

	/// Displayed in chat once the weather begins in earnest
	var/weather_message = span_userdanger("The wind begins to blow ferociously!")
	/// How long the weather lasts once it begins
	var/weather_duration = 2 MINUTES
	/// See above - this is the lowest possible duration
	var/weather_duration_lower = 2 MINUTES
	/// See above - this is the highest possible duration
	var/weather_duration_upper = 2.5 MINUTES
	/// The sound played to everyone on an affected z-level when weather is occuring (does not loop)
	var/weather_sound
	var/list/weather_listeners
	var/audio_loops = FALSE
	var/weather_channel = CHANNEL_WEATHER
	var/list/extra_sound_levels
	var/list/area_listeners
	var/list/area_playlist
	var/transition_loop
	var/main_loop
	/// Area overlay while the weather is occuring
	var/weather_overlay
	/// Color to apply to the area while weather is occuring
	var/weather_color

	/// Displayed once the weather is over
	var/end_message = span_danger("The wind relents its assault.")
	/// How long the "wind-down" graphic will appear before vanishing entirely
	var/end_duration = 30 SECONDS
	/// Sound that plays while weather is ending
	var/end_sound
	/// Area overlay while weather is ending
	var/end_overlay

	/// Types of area to affect
	var/area_type = /area/misc/space
	/// Areas to be affected by the weather, calculated when the weather begins
	VAR_FINAL/list/impacted_areas = list()
	/// Areas that are protected and excluded from the affected areas.
	var/list/protected_areas = list()
	var/protect_shelters = FALSE
	/// The list of z-levels that this weather is actively affecting
	VAR_FINAL/impacted_z_levels

	/// Since it's above everything else, this is the layer used by default.
	var/overlay_layer = AREA_LAYER
	/// Plane for the overlay
	var/overlay_plane = AREA_PLANE
	/// Used by mobs (or movables containing mobs, such as enviro bags) to prevent them from being affected by the weather.
	var/immunity_type

	// Started automatically on this Z level.
	var/scheduled = FALSE
	// Automatic weather waits until the admin weather finishes winding down.
	var/blocks_defaults = FALSE
	// The weather got cut short.
	var/interrupted = FALSE
	var/transition_timer

	/// The stage of the weather, from 1-4
	var/stage = END_STAGE
	/// takes the same value as stage by update_areas(). Used to prevent overlay error.
	VAR_PRIVATE/overlay_stage

	/// Weight amongst other eligible weather. If zero, will never happen randomly.
	var/probability = 0
	/// The z-level trait to affect when run randomly or when not overridden.
	var/target_trait = ZTRAIT_STATION
	/// For barometers to know when the next storm will hit
	var/next_hit_time = 0

	/// List of weather bitflags that determines effects (see \code\__DEFINES\weather.dm)
	var/weather_flags = NONE
	var/announce_weather = FALSE
	var/supplies_sent = FALSE
	var/supply_multiplier = 1
	var/min_supply_crates = 0
	var/max_supply_crates = 1
	var/advisory_instruction
	var/mob_effect_interval = 0
	COOLDOWN_DECLARE(mob_effect_cooldown)

	// cached sprites to go on area overlays.
	var/mutable_appearance/cached_weather_sprite_start
	var/mutable_appearance/cached_weather_sprite_process
	var/mutable_appearance/cached_weather_sprite_end
	var/mutable_appearance/cached_current_overlay // a quick access variable

/datum/weather/Destroy()
	clear_area_listeners()
	if(weather_listeners)
		stop_weather_audio()
	SSweather.admin_weather -= src
	SSweather.processing -= src
	if(recovery_timer)
		deltimer(recovery_timer)
	for(var/datum/weather_zone/zone as anything in cooling_zones)
		zone.release(src)
	return ..()

/area/proc/weather_protected_atmosphere()
	var/static/list/protected_areas = typecacheof(list(
		/area/station/engineering/atmos,
		/area/station/engineering/atmospherics_engine,
		/area/station/engineering/supermatter,
		/area/station/maintenance/disposal/incinerator,
		/area/station/science/mixing/chamber,
		/area/station/science/server,
		/area/station/server,
		/area/station/tcommsat/server,
	))
	return is_type_in_typecache(src, protected_areas)

/area/var/list/weather_zones

/datum/weather_zone
	var/area/region
	var/level
	var/list/active = list()
	var/list/temperatures = list()
	var/list/mixes
	var/datum/weather/recovery

/area/proc/start_weather_cooling(level, datum/weather/storm)
	var/key = "[level]"
	var/datum/weather_zone/zone = weather_zones?[key]
	if(!zone)
		zone = new
		zone.region = src
		zone.level = level
		LAZYSET(weather_zones, key, zone)
	zone.recovery = null
	zone.active |= storm
	return zone

/datum/weather_zone/proc/cooling_floor(baseline)
	for(var/datum/weather/event as anything in active)
		baseline = min(baseline, event.minimum_temperature)
	return baseline

/datum/weather_zone/proc/release(datum/weather/storm)
	active -= storm
	if(recovery == storm)
		recovery = null
	if(!recovery && !length(active) && region.weather_zones?["[level]"] == src)
		LAZYREMOVE(region.weather_zones, "[level]")

/datum/weather/New(list/z_levels, station_areas_only = FALSE, allow_indoors = null)
	. = ..()
	impacted_z_levels = islist(z_levels) ? z_levels.Copy() : z_levels

	if(station_areas_only)
		area_type = /area/station
	if(!isnull(allow_indoors))
		if(allow_indoors == WEATHER_COVERAGE_UNSHIELDED)
			protect_shelters = TRUE
		if(allow_indoors)
			weather_flags |= WEATHER_INDOORS
		else
			weather_flags &= ~WEATHER_INDOORS

	setup_weather_areas()
	generate_cached_weather_sprites()

/datum/weather/proc/is_weather_shelter(area/region)
	return protect_shelters && is_type_in_typecache(region, GLOB.weather_radiation_shelters)

/datum/weather/proc/weather_regions()
	var/list/regions = get_areas(area_type)
	if(area_type == /area/station)
		regions += get_areas(/area/paradise)
	return regions

/datum/weather/proc/reaches_region(area/region)
	for(var/level in impacted_z_levels)
		if(length(region.get_turfs_by_zlevel(level)))
			return TRUE
	return FALSE

/datum/weather/proc/setup_weather_areas()
	for(var/area/affected_area as anything in weather_regions())
		if(is_weather_shelter(affected_area) || is_type_in_list(affected_area, protected_areas))
			continue
		if(!(weather_flags & WEATHER_INDOORS) && !affected_area.outdoors)
			continue
		if(reaches_region(affected_area))
			impacted_areas |= affected_area

/datum/weather/proc/generate_cached_weather_sprites()
	if(telegraph_overlay)
		cached_weather_sprite_start = mutable_appearance(
			'icons/effects/weather_effects.dmi',
			telegraph_overlay,
			overlay_layer,
			overlay_plane,
			color = weather_color,
		)
	if(weather_overlay)
		cached_weather_sprite_process = mutable_appearance(
			'icons/effects/weather_effects.dmi',
			weather_overlay,
			overlay_layer,
			overlay_plane,
			color = weather_color,
		)
	if(end_overlay)
		cached_weather_sprite_end = mutable_appearance(
			'icons/effects/weather_effects.dmi',
			end_overlay,
			overlay_layer,
			overlay_plane,
			color = weather_color,
		)

/datum/weather/proc/telegraph()
	if(stage == STARTUP_STAGE)
		return
	stage = STARTUP_STAGE
	weather_duration = rand(weather_duration_lower, weather_duration_upper)
	next_hit_time = world.time + telegraph_duration
	SSweather.processing |= src
	var/list/station_levels = impacted_z_levels & SSmapping.levels_by_trait(ZTRAIT_STATION)
	if(supply_multiplier && !supplies_sent && min_supply_crates && length(station_levels))
		for(var/level in station_levels)
			if(deliver_weather_supplies(level))
				supplies_sent = TRUE
				break
		if(!supplies_sent)
			message_admins("[capitalize(name)] on Z-levels [jointext(station_levels, ", ")]: not enough clear Cargo lobby tiles for emergency supplies.")
	if(announce_weather && !istype(src, /datum/weather/fog/creeping))
		var/announced = FALSE
		if(length(station_levels))
			broadcast_weather_advisory(station_levels)
			announced = TRUE
		for(var/level in impacted_z_levels - station_levels)
			if(is_mining_level(level))
				broadcast_weather_advisory(list(level))
				announced = TRUE
		if(announced)
			var/advisory_delay = 3 SECONDS
			next_hit_time += advisory_delay
			transition_timer = addtimer(CALLBACK(src, PROC_REF(begin_telegraph)), advisory_delay, TIMER_STOPPABLE)
			return
	begin_telegraph()

/datum/weather/proc/begin_telegraph()
	SEND_GLOBAL_SIGNAL(COMSIG_WEATHER_TELEGRAPH(type))
	update_areas()
	if(transition_loop)
		update_weather_audio(transition_loop)
	if(telegraph_duration)
		send_alert(telegraph_message, telegraph_sound)
	transition_timer = addtimer(CALLBACK(src, PROC_REF(start)), telegraph_duration, TIMER_STOPPABLE)

/datum/weather/proc/start()
	if(stage >= MAIN_STAGE)
		return
	SEND_GLOBAL_SIGNAL(COMSIG_WEATHER_START(type))
	stage = MAIN_STAGE
	update_areas()
	if(cooling)
		start_cooling()
	send_alert(weather_message, weather_sound)
	if(main_loop)
		update_weather_audio(main_loop)
	if(!(weather_flags & (WEATHER_ENDLESS)))
		transition_timer = addtimer(CALLBACK(src, PROC_REF(wind_down)), weather_duration, TIMER_STOPPABLE)

/datum/weather/proc/wind_down()
	if(stage >= WIND_DOWN_STAGE)
		return
	SEND_GLOBAL_SIGNAL(COMSIG_WEATHER_WINDDOWN(type))
	stage = WIND_DOWN_STAGE
	if(transition_loop)
		update_weather_audio(transition_loop)
	else if(weather_listeners)
		stop_weather_audio()
	update_areas()
	send_alert(end_message, end_sound)
	transition_timer = addtimer(CALLBACK(src, PROC_REF(end)), end_duration, TIMER_STOPPABLE)

/datum/weather/proc/stop_admin_weather()
	resetting = TRUE
	if(stage == END_STAGE)
		if(recovery_timer)
			deltimer(recovery_timer)
			recover_air(TRUE)
		return
	interrupted = TRUE
	end()

/datum/weather/proc/end()
	if(stage == END_STAGE)
		return
	if(interrupted && transition_timer)
		deltimer(transition_timer)
	transition_timer = null
	SEND_GLOBAL_SIGNAL(COMSIG_WEATHER_END(type))
	stage = END_STAGE
	if(weather_listeners)
		stop_weather_audio()
	SSweather.processing -= src
	clear_area_listeners()
	update_areas()
	if(cooling)
		begin_recovery(min(3 * weather_duration, WEATHER_MAX_RECOVERY))
	else
		SSweather.admin_weather -= src

/// handles sending all alerts
/datum/weather/proc/send_alert(alert_msg, alert_sfx)
	for(var/z_level in impacted_z_levels)
		for(var/mob/player as anything in SSmobs.clients_by_zlevel[z_level])
			if(!can_get_alert(player))
				continue
			if(alert_msg)
				to_chat(player, alert_msg)
			if(alert_sfx)
				play_weather_sound(player, alert_sfx)

/datum/weather/proc/set_area_playlist(list/tracks)
	if(!(src in SSweather.admin_weather))
		return
	if(!extra_sound_levels)
		extra_sound_levels = impacted_z_levels - SSmapping.levels_by_trait(target_trait)
		if(!length(extra_sound_levels))
			extra_sound_levels = null
			return
		area_listeners = list()
	area_playlist = tracks
	sync_area_listeners()

/datum/weather/proc/sync_area_listeners()
	var/list/current = list()
	for(var/level in extra_sound_levels)
		for(var/list/players as anything in list(SSmobs.clients_by_zlevel[level], SSmobs.dead_players_by_zlevel[level]))
			for(var/mob/player as anything in players)
				if(!player.client || current[player])
					continue
				var/datum/component/area_sound_manager/manager = area_listeners[player]
				if(QDELETED(manager))
					manager = player.AddComponent(/datum/component/area_sound_manager, area_loop_pairs = area_playlist, remove_on = COMSIG_MOB_LOGOUT, acceptable_zs = extra_sound_levels)
				else if(manager.area_to_looping_type != area_playlist)
					manager.area_to_looping_type = area_playlist
					manager.change_the_track()
				current[player] = manager
	for(var/mob/player as anything in area_listeners - current)
		qdel(area_listeners[player])
	area_listeners = current

/datum/weather/proc/clear_area_listeners()
	for(var/mob/player as anything in area_listeners)
		qdel(area_listeners[player])
	area_listeners = null
	area_playlist = null
	extra_sound_levels = null

/client/var/alist/weather_audio_owners = alist()

/datum/weather/proc/release_weather_channel(client/listener)
	if(!listener || listener.weather_audio_owners[weather_channel] != src)
		return
	listener.weather_audio_owners[weather_channel] = null
	var/mob/player = listener.mob
	if(!player)
		return
	var/turf/location = get_turf(player)
	for(var/datum/weather/event as anything in SSweather.processing)
		if(event == src || event.weather_channel != weather_channel || !event.audio_loops || !event.weather_listeners?[listener])
			continue
		if(location && (location.z in event.impacted_z_levels) && event.can_get_alert(player))
			event.play_weather_sound(player, event.weather_listeners[listener], TRUE)
			return
	player.stop_sound_channel(weather_channel)

/datum/weather/proc/update_weather_audio(track, looping = TRUE)
	audio_loops = looping
	var/list/current = list()
	for(var/level in impacted_z_levels)
		for(var/list/players as anything in list(SSmobs.clients_by_zlevel[level], SSmobs.dead_players_by_zlevel[level]))
			for(var/mob/player as anything in players)
				var/client/listener = player.client
				if(!listener || current[listener] || !can_get_alert(player))
					continue
				current[listener] = track
				if(weather_listeners?[listener] != track || !listener.weather_audio_owners[weather_channel])
					play_weather_sound(player, track, looping)
	if(weather_listeners)
		for(var/client/listener as anything in weather_listeners - current)
			release_weather_channel(listener)
	weather_listeners = current

/datum/weather/proc/stop_weather_audio()
	for(var/client/listener as anything in weather_listeners)
		release_weather_channel(listener)
	weather_listeners = null

/datum/weather/proc/play_weather_sound(mob/player, alert_sfx, looping = FALSE)
	if(!player.client)
		return
	player.client.weather_audio_owners[weather_channel] = (src in SSweather.processing) ? src : null
	player.client?.sound_channel_initial_volumes[weather_channel] = 100
	player.stop_sound_channel(weather_channel)

	var/pref_volume = player.client?.prefs.read_player_preference(/datum/preference/numeric/volume/sound_weather_volume)
	SEND_SOUND(player, sound(alert_sfx, repeat = looping, channel = weather_channel, volume = pref_volume))

// the checks for if a mob should receive alerts, returns TRUE if can
/datum/weather/proc/can_get_alert(mob/player)
	var/turf/mob_turf = get_turf(player)
	if(isnull(mob_turf))
		return FALSE
	return TRUE

/datum/weather/proc/can_weather_act_mob(mob/living/mob_to_check)
	var/turf/mob_turf = get_turf(mob_to_check)

	if(!mob_turf)
		return FALSE

	if(!(mob_turf.z in impacted_z_levels))
		return FALSE

	if(!(mob_turf.loc in impacted_areas))
		return FALSE

	var/atom/to_check = mob_to_check
	while(!isturf(to_check))
		if(recursive_weather_protection_check(to_check))
			return FALSE
		to_check = to_check.loc
	return TRUE

/**
 * Returns TRUE if the atom should protect itself or its contents from weather
 */
/datum/weather/proc/recursive_weather_protection_check(atom/to_check)
	return HAS_TRAIT(to_check, TRAIT_WEATHER_IMMUNE) || (immunity_type && HAS_TRAIT(to_check, immunity_type))

// Runs once per weather tick while the weather is in full swing.
/datum/weather/proc/weather_act_environment()
	if(cooling)
		cool_air()

/area/var/list/weather_overlays

/datum/weather/proc/change_weather_overlay(area/region, mutable_appearance/previous, mutable_appearance/current)
	if(previous)
		region.update_weather_overlay(previous, impacted_z_levels, -1)
	if(current)
		region.update_weather_overlay(current, impacted_z_levels, 1)

/datum/weather_overlay
	var/list/counts = list()
	var/on_area = FALSE

/area/proc/update_weather_overlay(mutable_appearance/sprite, list/levels, delta, floors_only = FALSE)
	var/key = sprite.appearance
	var/datum/weather_overlay/overlay = weather_overlays?[key]
	if(!overlay)
		if(delta < 0)
			return
		overlay = new
		LAZYSET(weather_overlays, key, overlay)

	var/list/counts = overlay.counts
	var/list/changed
	for(var/level in levels)
		var/index = "[level]"
		if(delta > 0)
			if(!length(get_turfs_by_zlevel(level)))
				continue
			if(++counts[index] == 1)
				LAZYADD(changed, index)
		else if(counts[index] && !--counts[index])
			counts -= index
			LAZYADD(changed, index)

	if(!length(counts))
		LAZYREMOVE(weather_overlays, key)
	if(!changed)
		return

	var/add_tiles = delta > 0
	if(overlay.on_area)
		if(add_tiles)
			return
		cut_overlay(sprite)
		overlay.on_area = FALSE
		changed = counts
		add_tiles = TRUE
	else if(add_tiles)
		var/list/occupied = get_zlevel_turf_lists()
		var/cover_area = length(counts) == length(occupied)
		if(cover_area && floors_only)
			var/list/tiles = occupied[1]
			cover_area = length(occupied) == 1 && !(locate(/turf/open/lava) in tiles) && !(locate(/turf/open/openspace) in tiles)
		if(cover_area)
			add_overlay(sprite)
			overlay.on_area = TRUE
			changed = counts - changed
			add_tiles = FALSE

	for(var/index in changed)
		for(var/turf/tile as anything in get_turfs_by_zlevel(text2num(index)))
			if(add_tiles)
				if(!floors_only || istype(tile, /turf/open/floor))
					tile.add_overlay(sprite)
			else
				tile.cut_overlay(sprite)

/**
 * Affects the mob with whatever the weather does
 */
/datum/weather/proc/weather_act_mob(mob/living/living)
	return

/datum/weather/proc/update_areas(list/newly_given_areas = null)
	if(overlay_stage == stage && isnull(newly_given_areas))
		CRASH("update_areas() is called again while weather overlay is already set (and list/newly_given_areas doesn't exist). stage:[stage] / overlay_stage:[overlay_stage]")
	overlay_stage = stage

	if(!isnull(newly_given_areas) && !islist(newly_given_areas))
		CRASH("Expected a list of weather areas.")

	var/mutable_appearance/new_overlay
	switch(stage)
		if(STARTUP_STAGE)
			new_overlay = cached_weather_sprite_start
		if(MAIN_STAGE)
			new_overlay = cached_weather_sprite_process
		if(WIND_DOWN_STAGE)
			new_overlay = cached_weather_sprite_end

	if(isnull(newly_given_areas) || newly_given_areas == impacted_areas)
		if(new_overlay == cached_current_overlay)
			return
		for(var/area/region as anything in impacted_areas)
			change_weather_overlay(region, cached_current_overlay, new_overlay)
	else
		var/same_overlay = new_overlay == cached_current_overlay
		if(cached_current_overlay)
			var/list/removed = same_overlay ? impacted_areas - newly_given_areas : impacted_areas
			for(var/area/region as anything in removed)
				change_weather_overlay(region, cached_current_overlay, null)
		if(new_overlay)
			var/list/added = same_overlay ? newly_given_areas - impacted_areas : newly_given_areas
			for(var/area/region as anything in added)
				change_weather_overlay(region, null, new_overlay)
		impacted_areas = newly_given_areas.Copy()
	cached_current_overlay = new_overlay

/datum/weather/proc/add_advisory_lines(list/advisory_lines, z_level)
	if(advisory_instruction)
		advisory_lines += advisory_instruction

/datum/weather/proc/advisory_estimate(duration)
	if(duration < 5 SECONDS)
		return "a few seconds"
	var/interval = duration < 1 MINUTES ? 5 SECONDS : 30 SECONDS
	if(duration >= 5 MINUTES)
		interval = 1 MINUTES
	var/estimate = replacetext(DisplayTimeText(round(duration, interval), 1), " and ", " ")
	return "about [estimate]"

/proc/weather_advisory_title(z_level, weather_type)
	var/vent_fault = ispath(weather_type, /datum/weather/fog/creeping)
	if(is_station_level(z_level))
		return vent_fault ? "Station Ventilation Alert" : "Station Weather Advisory"
	if(is_mining_level(z_level))
		return vent_fault ? "Lavaland Ventilation Alert" : "Lavaland Weather Advisory"

/datum/weather/proc/broadcast_weather_advisory(list/levels)
	var/z_level = levels[1]
	var/advisory_title = weather_advisory_title(z_level, type)
	if(!advisory_title)
		return
	var/on_station = is_station_level(z_level)
	var/list/advisory_lines = list()
	if(!istype(src, /datum/weather/fog/creeping))
		if(weather_flags & WEATHER_INDOORS)
			advisory_title = "Bluespace Weather Anomaly Warning"
			var/affected_location = on_station ? "the station" : "Lavaland"
			advisory_lines += "Anomalous weather detected near [affected_location]. A nearby bluespace tunnel is extending its effects indoors."
		else
			advisory_lines += on_station ? "Station sensors detected a sudden change in local conditions." : "Mining sensors detected a sudden change on Lavaland."
		advisory_lines += "Forecast: [html_encode(capitalize(name))] in [advisory_estimate(telegraph_duration)]."
		advisory_lines += (weather_flags & WEATHER_ENDLESS) ? "No end in sight." : "Expected duration: [advisory_estimate(weather_duration)]."
		advisory_lines += on_station ? "Follow station safety instructions." : "Follow mining safety instructions and warn nearby crews."
	add_advisory_lines(advisory_lines, z_level)
	var/advisory = jointext(advisory_lines, "<br>")
	priority_announce(
		text = advisory,
		title = advisory_title,
		players = SSweather.get_weather_recipients(levels),
		sound = SSstation.announcer.get_rand_report_sound(),
		has_important_message = TRUE,
		encode_text = FALSE,
	)
	if(on_station)
		print_command_report(advisory, advisory_title, announce = FALSE)

/datum/weather/proc/deliver_weather_supplies(level)
	var/list/targets = list()
	var/list/lobbies = get_areas(/area/station/cargo/lobby, level)
	for(var/area/station/cargo/lobby/lobby in lobbies)
		for(var/turf/open/floor/tile in lobby.get_turfs_by_zlevel(level))
			if(can_land_supplies(tile))
				targets += tile

	if(!length(lobbies))
		var/list/request_consoles = SSmachines.get_machines_by_type_and_subtypes(/obj/machinery/computer/cargo/request)
		for(var/obj/machinery/computer/cargo/request/console as anything in request_consoles)
			if(console.z != level || !console.anchored)
				continue
			var/area/region = get_area(console)
			if(!istype(region, /area/station/cargo/office) && !istype(region, /area/station/hallway))
				continue
			if(istype(region, /area/station/hallway))
				var/near_cargo = FALSE
				for(var/turf/neighbor in range(1, console))
					if(istype(neighbor.loc, /area/station/cargo))
						near_cargo = TRUE
						break
				if(!near_cargo)
					continue
			var/list/nearby = lobby_floors(console)
			if(length(nearby) > length(targets))
				targets = nearby

	if(length(targets) < min_supply_crates)
		return 0
	var/count = rand(min_supply_crates, min(max_supply_crates, length(targets)))
	for(var/i in 1 to count)
		var/turf/open/floor/target = pick_n_take(targets)
		var/obj/structure/closet/supplypod/centcompod/pod = new
		pod.rubble_type = RUBBLE_NONE
		var/obj/structure/closet/crate/supplies = new(pod)
		fill_weather_crate(supplies)
		new /obj/effect/pod_landingzone(target, pod)
	return count

/datum/weather/proc/can_land_supplies(turf/open/floor/tile)
	if(tile.is_blocked_turf() || (locate(/mob/living) in tile) || (locate(/obj/effect/pod_landingzone) in tile))
		return FALSE
	if((locate(/obj/machinery/door) in tile) || (locate(/obj/structure/chair) in tile))
		return FALSE
	return TRUE

/datum/weather/proc/lobby_floors(obj/machinery/computer/cargo/request/console)
	var/list/targets = list()
	var/list/hallway_tiles = list()
	var/list/frontier = list(get_turf(console))
	var/list/visited = frontier.Copy()
	for(var/distance in 1 to 4)
		var/list/next_tiles = list()
		for(var/turf/origin as anything in frontier)
			for(var/direction in GLOB.cardinals)
				var/turf/open/floor/tile = get_step(origin, direction)
				if(!istype(tile) || (tile in visited))
					continue
				visited += tile
				if(!istype(tile.loc, /area/station/hallway) && !istype(tile.loc, /area/station/cargo/office))
					continue
				if(tile.is_blocked_turf(exclude_mobs = TRUE) || (locate(/obj/machinery/door) in tile))
					continue
				next_tiles += tile
				if(can_land_supplies(tile))
					if(istype(tile.loc, /area/station/hallway))
						hallway_tiles += tile
					else
						targets += tile
		frontier = next_tiles
	return length(hallway_tiles) ? hallway_tiles : targets

/datum/weather/proc/fill_weather_crate(obj/structure/closet/crate/supplies)
	return

#define WEATHER_COOLING_BATCHES 5
#define WEATHER_RECOVERY_STEP 1

/datum/weather
	// How much the air cools by each pass over the floors, in kelvin.
	var/cooling = 0
	var/minimum_temperature = T0C - 2
	var/list/affected_floors
	var/list/drift_temperatures
	var/batch = 0
	var/list/cooling_zones
	var/recovery_pending = FALSE
	var/resetting = FALSE
	var/recovery_timer
	var/recovery_deadline
	var/recovery_batches
	var/passes_left

/datum/weather/proc/start_cooling()
	affected_floors = list()
	cooling_zones = list()
	for(var/area/region as anything in impacted_areas)
		if(region.weather_protected_atmosphere())
			continue
		for(var/level in impacted_z_levels)
			var/list/tiles = region.get_turfs_by_zlevel(level)
			if(!length(tiles))
				continue
			var/datum/weather_zone/zone = region.start_weather_cooling(level, src)
			cooling_zones += zone
			for(var/turf/open/floor/tile in tiles)
				affected_floors += tile
				if(!tile.air)
					continue
				if(tile.planetary_atmos)
					if(!zone.mixes?[tile.initial_gas_mix])
						var/datum/gas_mixture/immutable/planetary/mix = new
						mix.parse_string_immutable(tile.initial_gas_mix)
						LAZYSET(zone.mixes, tile.initial_gas_mix, mix)
				else if(isnull(zone.temperatures[tile]) && tile.air.total_moles())
					zone.temperatures[tile] = min(T20C, tile.air.temperature)

/datum/weather/proc/cool_air()
	if(!batch)
		for(var/datum/weather_zone/zone as anything in cooling_zones)
			for(var/gas_string in zone.mixes)
				var/datum/gas_mixture/immutable/planetary/mix = zone.mixes[gas_string]
				var/datum/gas_mixture/immutable/planetary/normal = SSair.planetary[gas_string]
				var/target = zone.cooling_floor(normal.initial_temperature)
				if(mix.initial_temperature < target)
					mix.initial_temperature = min(target, mix.initial_temperature + WEATHER_RECOVERY_STEP)
				else if(mix.initial_temperature > minimum_temperature)
					mix.initial_temperature = max(minimum_temperature, mix.initial_temperature - cooling)
				else
					continue
				mix.garbage_collect()

	// Spread the atmos updates over a few ticks so we don't wake up the whole station at once.
	for(var/index = batch + 1, index <= length(affected_floors), index += WEATHER_COOLING_BATCHES)
		var/turf/open/floor/tile = affected_floors[index]
		if(!istype(tile) || !(tile.loc in impacted_areas) || !(tile.z in impacted_z_levels))
			continue
		if(!tile.air || tile.air.temperature <= minimum_temperature || !tile.air.total_moles())
			continue
		var/target = minimum_temperature
		if(tile.planetary_atmos)
			var/datum/gas_mixture/immutable/planetary/reservoir = tile.get_planetary_mix()
			target = max(target, reservoir.initial_temperature)
			if(tile.air.temperature <= target)
				continue
		tile.take_temperature(max(-cooling, target - tile.air.temperature))
	batch = (batch + 1) % WEATHER_COOLING_BATCHES

/datum/weather/proc/begin_recovery(linger)
	if(!affected_floors)
		SSweather.admin_weather -= src
		return
	for(var/datum/weather_zone/zone as anything in cooling_zones)
		zone.active -= src
		if(length(zone.active))
			cooling_zones -= zone
		else
			zone.recovery = src
	if((!length(cooling_zones) || !length(affected_floors)) && !length(drift_temperatures))
		finish_recovery()
		return
	batch = 0
	recovery_deadline = world.time + linger * 0.9
	recovery_batches = clamp(round(linger / (2 SECONDS)), 1, WEATHER_COOLING_BATCHES)
	recover_air(resetting)

/datum/weather/proc/has_ground_cover()
	return FALSE

/datum/weather/proc/finish_recovery()
	if(!has_ground_cover())
		SSweather.admin_weather -= src
	if(recovery_timer)
		deltimer(recovery_timer)
		recovery_timer = null
	for(var/datum/weather_zone/zone as anything in cooling_zones)
		zone.release(src)
	affected_floors.Cut()
	cooling_zones.Cut()

/datum/weather/proc/restore_drift_temperatures(instant = FALSE, list/active_drift)
	for(var/turf/open/floor/tile as anything in drift_temperatures)
		if(active_drift?[tile])
			continue
		var/area/region = tile?.loc
		if(istype(tile) && region && tile.air && tile.air.total_moles() && !region.weather_protected_atmosphere() && !region.weather_zones?["[tile.z]"])
			var/gap = drift_temperatures[tile] - tile.air.temperature
			if(gap > 0)
				tile.take_temperature(instant ? gap : min(gap, max(1, gap / (passes_left || 10))))
				if(tile.air.temperature < drift_temperatures[tile])
					continue
		drift_temperatures -= tile

/datum/weather/proc/recover_air(instant = FALSE)
	recovery_timer = null
	if(instant)
		batch = 0
	else if(!batch)
		passes_left = max(1, round((recovery_deadline - world.time) / (recovery_batches * (1 SECONDS))))
		for(var/datum/weather_zone/zone as anything in cooling_zones)
			if(zone.recovery != src)
				continue
			for(var/gas_string in zone.mixes)
				var/datum/gas_mixture/immutable/planetary/mix = zone.mixes[gas_string]
				var/datum/gas_mixture/immutable/planetary/normal = SSair.planetary[gas_string]
				var/gap = normal.initial_temperature - mix.initial_temperature
				mix.initial_temperature += min(gap, max(WEATHER_RECOVERY_STEP, gap / passes_left))
				mix.garbage_collect()
				if(mix.initial_temperature < normal.initial_temperature)
					recovery_pending = TRUE

	if(!batch && length(drift_temperatures))
		restore_drift_temperatures(instant)
		if(length(drift_temperatures))
			recovery_pending = TRUE
	var/stride = instant ? 1 : recovery_batches
	for(var/index = batch + 1, index <= length(affected_floors), index += stride)
		var/turf/open/floor/tile = affected_floors[index]
		if(!istype(tile) || !tile.air || !tile.air.total_moles())
			continue
		var/area/region = tile.loc
		var/datum/weather_zone/zone = region.weather_zones?["[tile.z]"]
		if(zone?.recovery != src)
			continue
		var/target = zone.temperatures[tile]
		if(tile.planetary_atmos)
			var/datum/gas_mixture/immutable/planetary/reservoir = instant ? SSair.planetary[tile.initial_gas_mix] : tile.get_planetary_mix()
			target = reservoir.initial_temperature
		if(isnull(target) || tile.air.temperature >= target)
			continue
		var/difference = target - tile.air.temperature
		tile.take_temperature(instant ? difference : min(difference, max(WEATHER_RECOVERY_STEP, difference / passes_left)))
		if(tile.air.temperature < target)
			recovery_pending = TRUE

	if(instant)
		finish_recovery()
		return
	batch = (batch + 1) % recovery_batches
	if(!batch)
		if(!recovery_pending || passes_left <= 1)
			finish_recovery()
			return
		recovery_pending = FALSE
	recovery_timer = addtimer(CALLBACK(src, PROC_REF(recover_air)), 1 SECONDS, TIMER_STOPPABLE)

/datum/controller/subsystem/weather/proc/cold_alarm_floor(z_level)
	var/coldest
	for(var/datum/weather/storm as anything in processing)
		if(storm.cooling && (storm.stage == MAIN_STAGE || storm.stage == WIND_DOWN_STAGE) && (z_level in storm.impacted_z_levels))
			if(!coldest || storm.minimum_temperature < coldest)
				coldest = storm.minimum_temperature
	return coldest

/proc/weather_suppresses_cold(temperature, cold_floor)
	if(!cold_floor)
		return FALSE
	var/threshold = cold_floor <= T0C - 30 ? T0C - 40 : T0C - 10
	return temperature >= threshold

/proc/weather_pressure_factor(turf/open/tile, temperature, cold_floor)
	if(!cold_floor || !istype(tile) || temperature >= T20C)
		return 1
	var/area/region = tile.loc
	var/datum/weather_zone/zone = region.weather_zones?["[tile.z]"]
	if(!length(zone?.active))
		return 1
	var/baseline = zone.temperatures[tile]
	if(tile.planetary_atmos)
		var/datum/gas_mixture/immutable/planetary/normal = SSair.planetary[tile.initial_gas_mix]
		baseline = min(T20C, normal.initial_temperature)
	if(!baseline || temperature >= baseline)
		return 1
	return baseline / max(temperature, zone.cooling_floor(baseline))

#undef WEATHER_COOLING_BATCHES
#undef WEATHER_RECOVERY_STEP
