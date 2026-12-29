#define ACID_RAIN_INTRO_DURATION (13.3 SECONDS)
#define ACID_RAIN_OUTRO_DURATION (20.7 SECONDS)

//Acid rain is part of the natural weather cycle in the humid forests of Planetstation, and cause acid damage to anyone unprotected.
/datum/weather/acid_rain
	weather_channel = CHANNEL_WEATHER_RAIN
	name = "acid rain"
	desc = "Corrosive rain gradually burns anyone caught without protection."

	announce_weather = TRUE
	telegraph_duration = 2 MINUTES
	telegraph_message = span_boldwarning("Acid rain in 2 minutes! Wear an acid proof raincoat.")

	weather_message = span_userdanger("<i>Acidic rain pours down around you! Cover up!</i>")
	weather_overlay = "acid_rain"
	weather_duration_lower = 1 MINUTES
	weather_duration_upper = 2.5 MINUTES

	end_duration = 10 SECONDS
	end_message = span_boldannounce("The downpour gradually slows to a light shower. It should be safe now.")

	area_type = /area
	target_trait = ZTRAIT_ACIDRAIN

	weather_flags = WEATHER_MOBS | WEATHER_BAROMETER
	immunity_type = TRAIT_ACIDSTORM_IMMUNE
	mob_effect_interval = 4 SECONDS

	min_supply_crates = 3
	max_supply_crates = 5

	var/rain_track
	var/rain_loop_timer
	var/rain_outro_timer

/datum/weather/acid_rain/start()
	if(stage != STARTUP_STAGE)
		return
	. = ..()
	var/outro_at = weather_duration - ACID_RAIN_OUTRO_DURATION
	var/continuous = weather_flags & WEATHER_ENDLESS
	if(!continuous && outro_at <= 0)
		begin_rain_outro()
		return
	rain_track = 'sound/weather/acid_rain/acidrain_start.ogg'
	weather_act_environment()
	if(continuous || outro_at > ACID_RAIN_INTRO_DURATION)
		rain_loop_timer = addtimer(CALLBACK(src, PROC_REF(begin_rain_loop)), ACID_RAIN_INTRO_DURATION, TIMER_STOPPABLE)
	if(!continuous)
		rain_outro_timer = addtimer(CALLBACK(src, PROC_REF(begin_rain_outro)), outro_at, TIMER_STOPPABLE)

/datum/weather/acid_rain/proc/begin_rain_loop()
	rain_loop_timer = null
	if(stage != MAIN_STAGE)
		return
	rain_track = 'sound/weather/acid_rain/acidrain_mid.ogg'
	weather_act_environment()

/datum/weather/acid_rain/proc/begin_rain_outro()
	rain_outro_timer = null
	if(stage != MAIN_STAGE)
		return
	rain_track = 'sound/weather/acid_rain/acidrain_end.ogg'
	weather_act_environment()

/datum/weather/acid_rain/weather_act_environment()
	if(!rain_track)
		return
	update_weather_audio(rain_track, rain_track == 'sound/weather/acid_rain/acidrain_mid.ogg')

/datum/weather/acid_rain/stop_weather_audio()
	if(rain_loop_timer)
		deltimer(rain_loop_timer)
		rain_loop_timer = null
	if(rain_outro_timer)
		deltimer(rain_outro_timer)
		rain_outro_timer = null
	rain_track = null
	return ..()

/datum/weather/acid_rain/add_advisory_lines(list/advisory_lines, z_level)
	if(is_station_level(z_level) && supply_multiplier)
		advisory_lines += supplies_sent ? "Acid proof raincoat materials are on their way to the Cargo lobby." : "Acid proof raincoat delivery unavailable."
	else
		advisory_lines += "Acid rain can burn skin and corrode gear."

/datum/weather/acid_rain/fill_weather_crate(obj/structure/closet/crate/supplies)
	supplies.name = "emergency acid proof raincoat supplies"
	supplies.desc = "Use two plastic sheets per acid proof raincoat. Each crate supplies [5 * supply_multiplier] people."
	new /obj/item/stack/sheet/plastic(supplies, 10 * supply_multiplier)

/datum/weather/acid_rain/weather_act_mob(mob/living/victim)
	if(victim.stat != CONSCIOUS || victim.health <= victim.crit_threshold)
		return
	if(!prob(max(0, 100 - victim.getarmor(null, ACID))))
		return

	if(ishuman(victim))
		var/mob/living/carbon/human/human = victim
		human.acid_act(6, 20, stop_at_crit = TRUE)
	else if(victim.health > 1)
		victim.acid_act(min(6, victim.health - victim.crit_threshold, victim.health - 1), 20)

#define ACID_RAIN_FRAMES 18
#define ACID_RAIN_PATTERN_SIZE 48

/datum/weather/acid_rain/proc/rain_pattern()
	var/static/list/pattern
	if(pattern)
		return pattern
	var/list/frames = list()
	for(var/frame in 1 to ACID_RAIN_FRAMES)
		frames += icon('icons/effects/weather_effects.dmi', "acid_rain", SOUTH, frame)
	var/list/phases = list()
	for(var/offset in 0 to ACID_RAIN_FRAMES - 1)
		var/icon/animation = new()
		for(var/frame in 1 to ACID_RAIN_FRAMES)
			animation.Insert(frames[1 + ((frame - 1 + offset) % ACID_RAIN_FRAMES)], "", SOUTH, frame)
		phases += mutable_appearance(animation, "", overlay_layer, overlay_plane, appearance_flags = RESET_TRANSFORM, color = weather_color)
	pattern = list()
	for(var/y in 0 to ACID_RAIN_PATTERN_SIZE - 1)
		for(var/x in 0 to ACID_RAIN_PATTERN_SIZE - 1)
			var/group = (x % 2) + 2 * (y % 3)
			pattern += phases[1 + group + 6 * rand(0, 2)]
	return pattern

/datum/weather/acid_rain/change_weather_overlay(area/region, mutable_appearance/previous, mutable_appearance/current)
	var/static/list/active_regions = list()
	for(var/level in impacted_z_levels)
		if(!length(region.get_turfs_by_zlevel(level)))
			continue
		var/key = "[REF(region)]-[level]"
		if(current)
			if(++active_regions[key] > 1)
				continue
		else
			if(!active_regions[key] || --active_regions[key])
				continue
			active_regions -= key
		apply_rain_pattern(region, level, key, active_regions, rain_pattern())

/datum/weather/acid_rain/proc/apply_rain_pattern(area/region, level, key, list/active_regions, list/pattern)
	set waitfor = FALSE
	var/static/list/updating = list()
	if(updating[key])
		return
	updating[key] = TRUE
	var/adding
	do
		adding = !!active_regions[key]
		var/count = 0
		for(var/turf/tile as anything in region.get_turfs_by_zlevel(level))
			var/mutable_appearance/rain = pattern[1 + (tile.x % ACID_RAIN_PATTERN_SIZE) + (tile.y % ACID_RAIN_PATTERN_SIZE) * ACID_RAIN_PATTERN_SIZE]
			if(adding)
				tile.add_overlay(rain)
			else
				tile.cut_overlay(rain)
			if(!(++count % 128))
				CHECK_TICK
	while(adding != !!active_regions[key])
	updating -= key

#undef ACID_RAIN_PATTERN_SIZE
#undef ACID_RAIN_FRAMES
#undef ACID_RAIN_INTRO_DURATION
#undef ACID_RAIN_OUTRO_DURATION
