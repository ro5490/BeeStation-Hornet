/// Used for all kinds of weather, ex. lavaland ash storms.
SUBSYSTEM_DEF(weather)
	name = "Weather"
	ss_flags = SS_BACKGROUND
	dependencies = list(
		/datum/controller/subsystem/mapping,
	)
	wait = 1 SECONDS
	runlevels = RUNLEVEL_GAME

	/// The weather instances that are currently processing
	var/list/processing = list()
	/// An associative list of z-levels to possible weathers
	var/list/eligible_zlevels = list()
	var/list/map_weather = list()
	var/list/default_overrides = list()
	var/list/admin_weather = list()
	/// Used by barometers to know when the next storm is coming
	var/list/next_hit_by_zlevel = list()

/datum/controller/subsystem/weather/Initialize()
	for(var/datum/weather/weather_type as anything in subtypesof(/datum/weather))
		// any weather with a probability set may occur at random
		if (!weather_type::probability)
			continue

		for(var/z in SSmapping.levels_by_trait(weather_type::target_trait))
			LAZYINITLIST(eligible_zlevels["[z]"])
			eligible_zlevels["[z]"][weather_type] = weather_type::probability
	map_weather = eligible_zlevels.Copy()
	return SS_INIT_SUCCESS

/datum/controller/subsystem/weather/get_metrics()
	. = ..()
	var/list/cust = list()
	cust["processing"] = length(processing)
	.["custom"] = cust

/datum/controller/subsystem/weather/fire(resumed = FALSE)
	// process active weather
	for(var/datum/weather/weather_event as anything in processing)
		if(weather_event.extra_sound_levels)
			weather_event.sync_area_listeners()
		if(weather_event.weather_listeners)
			var/track = weather_event.stage == MAIN_STAGE ? weather_event.main_loop : weather_event.transition_loop
			if(track)
				weather_event.update_weather_audio(track)
		if(weather_event.stage != MAIN_STAGE)
			continue
		weather_event.weather_act_environment()
		if(!(weather_event.weather_flags & WEATHER_MOBS))
			continue
		if(weather_event.mob_effect_interval)
			if(COOLDOWN_TIMELEFT(weather_event, mob_effect_cooldown))
				continue
			COOLDOWN_START(weather_event, mob_effect_cooldown, weather_event.mob_effect_interval)

		for(var/mob/living/act_on as anything in GLOB.mob_living_list)
			if(act_on.z && !(act_on.z in weather_event.impacted_z_levels))
				continue
			if(weather_event.can_weather_act_mob(act_on))
				weather_event.weather_act_mob(act_on)

	// start random weather on relevant levels
	for(var/key in eligible_zlevels)
		start_default_weather(key)

/datum/controller/subsystem/weather/proc/start_default_weather(key)
	var/level = text2num(key)
	if(default_weather_blocked(level))
		return
	var/list/choices = eligible_zlevels[key]
	if(!length(choices))
		return
	var/datum/weather/weather_type = pick_weight(choices)
	var/list/schedule = default_overrides[key]
	var/delay = initial(weather_type.weather_duration_upper)
	if(!schedule)
		run_weather(weather_type, level, scheduled = TRUE)
	else
		var/datum/weather/event = run_admin_weather(
			weather_type, level, schedule["indoors"],
			scheduled = TRUE,
			continuous = schedule["continuous"],
			supply_multiplier = schedule["supplies_sent"] ? 0 : 2,
		)
		if(event)
			if(event.supplies_sent)
				schedule["supplies_sent"] = TRUE
			if(event.weather_flags & WEATHER_ENDLESS)
				eligible_zlevels -= key
				return
			delay = max(0, event.next_hit_time - world.time) + event.weather_duration + event.end_duration
	eligible_zlevels -= key
	delay += rand(WEATHER_MIN_INTERVAL, WEATHER_MAX_INTERVAL)
	next_hit_by_zlevel[key] = addtimer(CALLBACK(src, PROC_REF(make_eligible), key, choices), delay, TIMER_UNIQUE|TIMER_STOPPABLE)

/datum/controller/subsystem/weather/proc/run_weather(datum/weather/weather_datum_type, z_levels, scheduled = FALSE)
	if (!ispath(weather_datum_type, /datum/weather))
		CRASH("run_weather called with invalid weather_datum_type: [weather_datum_type || "null"]")

	if (isnull(z_levels))
		z_levels = SSmapping.levels_by_trait(initial(weather_datum_type.target_trait))
	else if (IS_FINITE(z_levels))
		z_levels = list(z_levels)
	else if (!islist(z_levels))
		CRASH("run_weather called with invalid z_levels: [z_levels || "null"]")

	if(ispath(weather_datum_type, /datum/weather/fog/creeping))
		return null
	var/datum/weather/new_weather = new weather_datum_type(z_levels)
	new_weather.scheduled = scheduled
	new_weather.telegraph()
	return new_weather

/datum/controller/subsystem/weather/proc/run_admin_weather(
	datum/weather/weather_type,
	level,
	indoors,
	duration = null,
	scheduled = FALSE,
	announce_weather = null,
	continuous = FALSE,
	supply_multiplier = 1,
	multi_weather = FALSE,
)
	if(ispath(weather_type, /datum/weather/fog/creeping))
		if(scheduled)
			return null
		continuous = TRUE
		duration = null
	var/list/levels = islist(level) ? level : list(level)
	if(!length(levels))
		return null
	var/datum/weather/new_weather = new weather_type(levels, is_station_level(levels[1]), indoors)
	levels = new_weather.impacted_z_levels
	if(!length(new_weather.impacted_areas))
		qdel(new_weather)
		return null
	if(!isnull(duration))
		new_weather.weather_duration_lower = duration
		new_weather.weather_duration_upper = duration
	if(continuous)
		new_weather.weather_flags |= WEATHER_ENDLESS
	else
		new_weather.weather_flags &= ~WEATHER_ENDLESS
	if(istype(new_weather, /datum/weather/floor_is_lava) || istype(new_weather, /datum/weather/void_storm))
		new_weather.weather_flags |= WEATHER_MOBS
	new_weather.scheduled = scheduled
	new_weather.supply_multiplier = supply_multiplier
	new_weather.blocks_defaults = !scheduled || continuous
	if(!scheduled)
		new_weather.telegraph_duration = max(new_weather.telegraph_duration, WEATHER_ADMIN_WINDUP)
		for(var/datum/weather/existing as anything in replacement_events(weather_type, levels, multi_weather))
			if(existing.scheduled)
				interrupt_default(existing)
			else
				existing.stop_admin_weather()
	if(!isnull(announce_weather))
		new_weather.announce_weather = announce_weather
	admin_weather += new_weather
	new_weather.telegraph()
	return new_weather

/datum/controller/subsystem/weather/proc/get_weather_recipients(list/z_levels)
	var/list/recipients = list()
	for(var/mob/player as anything in GLOB.player_list)
		var/turf/location = get_turf(player)
		if(location && (location.z in z_levels))
			recipients += player
	return recipients

/datum/controller/subsystem/weather/proc/default_weather_blocked(level)
	for(var/datum/weather/event as anything in processing)
		if(event.blocks_defaults && (level in event.impacted_z_levels))
			return TRUE
	return FALSE

/datum/controller/subsystem/weather/proc/admin_weather_levels()
	var/list/levels = list()
	for(var/key in default_overrides)
		levels |= text2num(key)
	for(var/datum/weather/event as anything in admin_weather)
		levels |= event.impacted_z_levels
	return levels

/datum/controller/subsystem/weather/proc/stop_admin_weather(list/levels)
	var/changed = FALSE
	for(var/datum/weather/event as anything in admin_weather)
		if(!length(event.impacted_z_levels & levels))
			continue
		event.stop_admin_weather()
		changed = TRUE
	for(var/level in levels)
		if(default_overrides["[level]"])
			change_default_weather(level, null, null)
			changed = TRUE
	return changed

/datum/controller/subsystem/weather/proc/stop_default_weather(level)
	for(var/datum/weather/event as anything in processing)
		if(event.scheduled && (level in event.impacted_z_levels))
			interrupt_default(event)

/datum/controller/subsystem/weather/proc/interrupt_default(datum/weather/event)
	event.interrupted = TRUE
	event.end()
	for(var/level in event.impacted_z_levels)
		var/key = "[level]"
		var/list/schedule = default_overrides[key]
		if(schedule?["continuous"])
			eligible_zlevels[key] = schedule["choices"]

/datum/controller/subsystem/weather/proc/replacement_events(weather_type, list/levels, multi_weather)
	var/list/events = list()
	for(var/datum/weather/event as anything in processing)
		if(!length(levels & event.impacted_z_levels))
			continue
		if(multi_weather && !(ispath(weather_type, /datum/weather/fog) && istype(event, /datum/weather/fog)))
			continue
		if(istype(event, /datum/weather/void_storm) && (event.weather_flags & WEATHER_ENDLESS) && !(event in admin_weather))
			continue
		events += event
	return events

/datum/controller/subsystem/weather/proc/change_default_weather(level, datum/weather/weather_type, indoors, continuous = FALSE)
	var/key = "[level]"
	if(ispath(weather_type, /datum/weather/fog/creeping))
		return FALSE
	var/list/choices = map_weather[key]
	if(weather_type)
		var/datum/weather/preview = new weather_type(list(level), is_station_level(level), indoors)
		var/valid = length(preview.impacted_areas)
		qdel(preview)
		if(!valid)
			return FALSE
		choices = list()
		choices[weather_type] = 1
		default_overrides[key] = list("indoors" = indoors, "continuous" = continuous, "choices" = choices)
	else
		default_overrides -= key

	stop_default_weather(level)
	if(next_hit_by_zlevel[key])
		deltimer(next_hit_by_zlevel[key])
		next_hit_by_zlevel -= key
	eligible_zlevels -= key
	if(length(choices))
		eligible_zlevels[key] = choices
	return TRUE

/datum/controller/subsystem/weather/proc/make_eligible(z, possible_weather)
	eligible_zlevels[z] = possible_weather
	next_hit_by_zlevel -= z
