#define SNOW_DUSTING 55

/datum/weather/snow_storm
	weather_channel = CHANNEL_WEATHER_SNOW
	name = "snow storm"
	desc = "Heavy snowfall blankets the ground and chills the surrounding air."
	probability = 90
	min_supply_crates = 1

	telegraph_message = span_warning("A few snowflakes drift down and dust the ground.")
	telegraph_duration = 30 SECONDS
	telegraph_overlay = "light_snow"
	transition_loop = 'sound/weather/light_snow.ogg'

	weather_message = span_userdanger("The snowfall thickens and the air turns bitterly cold. Bundle up or find warmth!")
	weather_overlay = "snow_storm"
	main_loop = 'sound/weather/snow_storm.ogg'
	weather_duration_lower = 1 MINUTES
	weather_duration_upper = 2.5 MINUTES

	end_duration = 30 SECONDS
	end_overlay = "light_snow"
	end_message = span_boldannounce("The wind eases. A light snow continues to fall.")

	target_trait = ZTRAIT_AWAY
	weather_flags = WEATHER_BAROMETER | WEATHER_STRICT_ALERT

	var/snow_timer
	var/snow_opacity = 215
	var/mutable_appearance/ground_snow
	cooling = 5
	minimum_temperature = T0C - 30

/datum/weather/snow_storm/light
	name = "light snow"
	desc = "Gentle snowfall dusts the ground and cools the surrounding air."
	probability = 0
	min_supply_crates = 0
	telegraph_duration = 0
	weather_message = span_notice("Snowflakes drift gently down. The air begins to cool.")
	weather_overlay = "light_snow"
	main_loop = 'sound/weather/light_snow.ogg'
	end_message = span_notice("The last few snowflakes drift down.")
	end_duration = 10 SECONDS
	cooling = 2
	minimum_temperature = T0C - 2
	snow_opacity = 165

/datum/weather/snow_storm/fill_weather_crate(obj/structure/closet/crate/supplies)
	supplies.name = "emergency winter coats and boots"
	for(var/i in 1 to (6 * supply_multiplier))
		new /obj/item/clothing/suit/hooded/wintercoat(supplies)
		new /obj/item/clothing/shoes/winterboots(supplies)

/datum/weather/snow_storm/add_advisory_lines(list/advisory_lines, z_level)
	if(is_station_level(z_level))
		advisory_lines += "Engineering and Atmospherics, heat the station immediately."
		if(supplies_sent)
			advisory_lines += "Coats and boots inbound to the Cargo lobby. Monitor temperatures while cold alarms pause."
			return
	else
		advisory_lines += "Wear cold protection and find a heated shelter."
	advisory_lines += "Monitor room temperatures. Local cold alarms will pause."

/datum/weather/snow_storm/New(z_levels, station_areas_only = FALSE, allow_indoors = null)
	// Admins can make it snow outside of away missions too.
	if(!isnull(allow_indoors))
		area_type = /area
	return ..()

/datum/weather/snow_storm/setup_weather_areas()
	. = ..()
	for(var/area/region as anything in impacted_areas)
		if(region.weather_protected_atmosphere())
			impacted_areas -= region

/datum/weather/snow_storm/begin_telegraph()
	. = ..()
	set_ground_snow(SNOW_DUSTING)

/datum/weather/snow_storm/start()
	if(stage != STARTUP_STAGE)
		return
	. = ..()
	set_ground_snow(snow_opacity)

/datum/weather/snow_storm/stop_admin_weather()
	if(snow_timer)
		deltimer(snow_timer)
		melt_snow()
	return ..()

/datum/weather/snow_storm/begin_recovery(linger)
	if(!interrupted)
		snow_timer = addtimer(CALLBACK(src, PROC_REF(melt_snow)), linger, TIMER_STOPPABLE)
	. = ..()
	if(interrupted)
		melt_snow()

/datum/weather/snow_storm/has_ground_cover()
	return !!snow_timer

/datum/weather/snow_storm/proc/melt_snow()
	snow_timer = null
	set_ground_snow(0)
	if(!recovery_timer)
		SSweather.admin_weather -= src

// Draw the snow under walls and objects so we can leave the floor tiles alone.
/datum/weather/snow_storm/proc/set_ground_snow(opacity)
	// Leave the snow in place until the last storm using this overlay clears.
	if(ground_snow?.alpha == opacity)
		return
	var/mutable_appearance/previous = ground_snow
	ground_snow = opacity ? mutable_appearance('icons/turf/snow.dmi', "snow", ABOVE_OPEN_TURF_LAYER, FLOOR_PLANE, opacity) : null
	for(var/area/region as anything in impacted_areas)
		if(previous)
			region.update_weather_overlay(previous, impacted_z_levels, -1, floors_only = TRUE)
		if(ground_snow)
			region.update_weather_overlay(ground_snow, impacted_z_levels, 1, floors_only = TRUE)

#undef SNOW_DUSTING
