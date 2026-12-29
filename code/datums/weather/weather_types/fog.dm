/datum/weather/fog
	name = "fog"
	advisory_instruction = "Expect reduced visibility. Keep nearby landmarks in sight."
	desc = "Cool mist settles over the ground, reducing distant objects to silhouettes."
	area_type = /area
	target_trait = ZTRAIT_ACIDRAIN

	telegraph_message = span_notice("Thin wisps of mist begin to drift across the ground.")
	telegraph_duration = 45 SECONDS
	weather_message = span_warning("The fog thickens. Distant shapes fade into shadow.")
	weather_duration_lower = 2 MINUTES
	weather_duration_upper = 4 MINUTES
	end_message = span_notice("The fog starts to lift.")
	end_duration = 30 SECONDS

	var/list/viewers_in_fog = list()
	var/list/camera_eyes = list()
	var/list/feed_overlays = list()
	var/list/feed_tiles = list()
	var/list/feed_veils = list()
	var/current_density = 0
	var/transition_end
	var/fog_state = "medium"
	var/mist_strength = 0.95
	var/identification_limit = 4 // Base distance in tiles at which fog hides identities.
	var/tint = "#ffffff"
	var/floor_mist_tint
	var/light_absorption = 0
	var/bank_depth = 0.18
	var/bank_speed = 3
	var/list/bank_densities = list()
	var/list/boundary = list()
	var/list/drift = list()
	var/list/settled
	var/list/mist_bounds
	var/list/drift_fade_steps = list()
	var/next_spread = 0
	var/drift_range = 12
	var/glowing = FALSE
	var/ground_mist = FALSE

/datum/weather/fog/light
	name = "light fog"
	weather_message = span_notice("A light fog settles in. Distant outlines soften.")
	fog_state = "light"
	mist_strength = 0.8
	identification_limit = 5

/datum/weather/fog/heavy
	name = "heavy fog"
	weather_message = span_warning("Heavy fog closes in. You can barely see more than a few steps ahead.")
	fog_state = "heavy"
	mist_strength = 1
	identification_limit = 3
	bank_depth = 0.08

/datum/weather/fog/mist
	name = "mist"
	weather_message = span_notice("Thin ribbons of mist curl around your feet.")
	fog_state = "light"
	mist_strength = 0.55
	ground_mist = TRUE
	identification_limit = INFINITY

/datum/weather/fog/rolling
	name = "rolling fog"
	weather_message = span_warning("Thick banks of fog roll past, briefly clearing between gusts.")
	fog_state = "heavy"
	identification_limit = 3
	bank_depth = 0.68
	bank_speed = 11

/datum/weather/fog/freezing
	name = "freezing fog"
	weather_message = span_notice("Pale blue fog settles in, glittering with tiny ice crystals. The air begins to cool.")
	desc = "Icy fog chills the air and reduces visibility."
	advisory_instruction = "Wear cold protection. Temperatures may drop to -2°C. Monitor temperatures while cold alarms pause."
	cooling = 2
	minimum_temperature = T0C - 2
	tint = "#a3d8ff"
	glowing = TRUE

/datum/weather/fog/freezing/start()
	if(stage != STARTUP_STAGE)
		return
	. = ..()
	drift_temperatures = list()

/datum/weather/fog/freezing/weather_act_environment()
	if(!batch)
		restore_drift_temperatures(FALSE, drift)
		for(var/turf/open/floor/tile in drift)
			var/area/region = tile.loc
			if(region.weather_protected_atmosphere() || region.weather_zones?["[tile.z]"])
				continue
			if(!tile.air || !tile.air.total_moles() || tile.air.temperature <= minimum_temperature)
				continue
			if(isnull(drift_temperatures[tile]))
				drift_temperatures[tile] = min(T20C, tile.air.temperature)
			tile.take_temperature(max(-cooling * drift[tile], minimum_temperature - tile.air.temperature))
	return ..()

/datum/weather/fog/smog
	name = "industrial smog"
	weather_message = span_warning("A dirty yellow haze hangs in the air.")
	tint = "#ffca62"
	bank_speed = 1

/datum/weather/fog/black
	name = "black fog"
	weather_message = span_warning("The light fades as black fog closes in around you.")
	fog_state = "heavy"
	identification_limit = 2.5
	mist_strength = 1
	bank_depth = 0.04
	tint = "#231f30"

/datum/weather/fog/bioluminescent
	name = "bioluminescent fog"
	weather_message = span_notice("Tiny flecks of blue-green light drift through the fog.")
	tint = "#5affcc"
	glowing = TRUE

/datum/weather/fog/generate_cached_weather_sprites()
	cached_weather_sprite_start = mutable_appearance('icons/effects/weather/fog/mist.dmi', "mist", overlay_layer, overlay_plane)
	cached_weather_sprite_process = mutable_appearance('icons/effects/weather/fog/mist.dmi', "fog", overlay_layer, overlay_plane)
	cached_weather_sprite_process.alpha = round(255 * mist_strength)
	cached_weather_sprite_start.color = tint
	cached_weather_sprite_process.color = tint
	cached_weather_sprite_end = cached_weather_sprite_start

/datum/weather/fog/can_get_alert(mob/player)
	return get_area(player) in impacted_areas

/datum/weather/fog/update_areas(list/newly_given_areas)
	. = ..()
	if(stage == END_STAGE)
		stop_fog()
		return
	if(isnull(newly_given_areas))
		switch(stage)
			if(STARTUP_STAGE)
				find_boundary()
				transition_end = world.time + telegraph_duration
				START_PROCESSING(SSprocessing, src)
			if(WIND_DOWN_STAGE)
				transition_end = world.time + end_duration
	process()

/datum/weather/fog/process()
	bank_densities.Cut()
	if(world.time >= next_spread && (length(boundary) || length(drift)))
		next_spread = world.time + 1 SECONDS
		spread_fog()
		if(stage == END_STAGE)
			return
	var/remaining = max(0, transition_end - world.time)
	var/density = 1
	if(stage == STARTUP_STAGE && telegraph_duration && !settled)
		density = 1 - remaining / telegraph_duration
	else if(stage == WIND_DOWN_STAGE && end_duration)
		density = remaining / end_duration

	var/list/current_viewers = list()
	current_density = density
	var/list/active_eyes = list()
	for(var/mob/viewer as anything in GLOB.player_list)
		if(!viewer.client || density <= 0 || (!isobserver(viewer) && (!isliving(viewer) || viewer.stat == DEAD)))
			continue
		var/atom/eye = viewer.client.eye
		var/turf/viewpoint = get_turf(eye)
		if(!viewpoint || !(viewpoint.z in impacted_z_levels))
			continue
		if(!viewers_in_fog[viewer])
			RegisterSignals(viewer, list(COMSIG_MOVABLE_MOVED, COMSIG_MOB_UPDATE_SIGHT, COMSIG_MOB_SET_MOB_EYE), PROC_REF(on_viewer_changed))
		if(isaicamera(eye) && !isobserver(viewer))
			active_eyes[eye] = viewer
			if(!camera_eyes[eye])
				RegisterSignal(eye, COMSIG_MOVABLE_MOVED, PROC_REF(on_camera_moved))
		current_viewers[viewer] = TRUE
		refresh_view(viewer)
	for(var/mob/camera/ai_eye/eye as anything in camera_eyes - active_eyes)
		if(!QDELETED(eye))
			UnregisterSignal(eye, COMSIG_MOVABLE_MOVED)
	camera_eyes = active_eyes
	update_camera_feeds()
	for(var/mob/viewer as anything in viewers_in_fog - current_viewers)
		untrack_viewer(viewer)
	viewers_in_fog = current_viewers

/datum/weather/fog/proc/stop_fog()
	STOP_PROCESSING(SSprocessing, src)
	for(var/mob/viewer as anything in viewers_in_fog)
		untrack_viewer(viewer)
	viewers_in_fog.Cut()
	for(var/mob/camera/ai_eye/eye as anything in camera_eyes)
		if(!QDELETED(eye))
			UnregisterSignal(eye, COMSIG_MOVABLE_MOVED)
	camera_eyes.Cut()
	for(var/atom/movable/screen/feed as anything in feed_overlays)
		if(!QDELETED(feed))
			feed.cut_overlay(feed_overlays[feed])
	feed_overlays.Cut()
	feed_veils.Cut()
	feed_tiles.Cut()
	boundary.Cut()
	drift.Cut()
	drift_fade_steps.Cut()
	bank_densities.Cut()

/datum/weather/fog/Destroy()
	end()
	return ..()
