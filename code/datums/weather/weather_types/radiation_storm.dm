GLOBAL_LIST_INIT(weather_radiation_shelters, typecacheof(list(
	/area/station/maintenance,
	/area/station/ai_monitored/turret_protected/ai_upload,
	/area/station/ai_monitored/turret_protected/ai_upload_foyer,
	/area/station/ai_monitored/turret_protected/ai,
	/area/station/commons/storage/emergency/starboard,
	/area/station/commons/storage/emergency/port,
	/area/shuttle,
	/area/station/security/prison/asteroid/shielded,
	/area/station/security/prison/asteroid/service,
	/area/misc/space/nearstation,
	/area/station/solars,
	/area/station/security/prison,
	/area/station/holodeck/prison,
	/area/station/holodeck/debug,
)))

//Radiation storms occur when the station passes through an irradiated area, and irradiate anyone not standing in protected areas (maintenance, emergency storage, etc.)
/datum/weather/rad_storm
	name = "radiation storm"
	advisory_instruction = "Wear radiation protection or seek a shielded area."
	desc = "A cloud of intense radiation passes through the area dealing rad damage to those who are unprotected."

	telegraph_duration = 40 SECONDS
	telegraph_message = span_warning("Radiation levels are rising. Seek shelter in a shielded area.")

	weather_message = span_userdanger("<i>You feel waves of heat wash over you! Find shelter!</i>")
	weather_overlay = "rad_storm"
	weather_duration_lower = 1 MINUTES
	weather_duration_upper = 2.5 MINUTES

	weather_color = "#00ff0dff"

	end_duration = 10 SECONDS
	end_message = span_notice("The air seems to be cooling off again.")

	area_type = /area
	protect_shelters = TRUE
	target_trait = ZTRAIT_STATION

	weather_flags = (WEATHER_MOBS | WEATHER_INDOORS)

	var/list/playlist = list()

/datum/controller/subsystem/weather/var/list/radiation_alerts = list()

/datum/controller/subsystem/weather/proc/start_radiation_alert(datum/source, list/levels, list/playlist)
	for(var/level in levels)
		for(var/area/place as anything in SSmapping.areas_in_z["[level]"])
			playlist[place] = istype(place, /area/station/maintenance) ? /datum/looping_sound/rad_alert_inside : /datum/looping_sound/rad_alert_outside
	radiation_alerts[source] = levels
	GLOB.rad_storm_sounds += playlist

/datum/controller/subsystem/weather/proc/finish_radiation_alert(datum/source, list/playlist)
	radiation_alerts -= source
	var/list/remaining = list()
	for(var/datum/alert as anything in radiation_alerts)
		remaining |= radiation_alerts[alert]
	for(var/area/place as anything in playlist)
		var/still_active = FALSE
		for(var/level in remaining)
			if(length(place.get_turfs_by_zlevel(level)))
				still_active = TRUE
				break
		if(!still_active)
			GLOB.rad_storm_sounds -= place
	return remaining

/datum/weather/rad_storm/begin_telegraph()
	status_alarm(TRUE)
	SSweather.start_radiation_alert(src, impacted_z_levels, playlist)
	set_area_playlist(playlist)
	return ..()

/datum/weather/rad_storm/can_weather_act_mob(mob/living/mob_to_check)
	if(!ishuman(mob_to_check))
		return FALSE
	if(HAS_TRAIT(mob_to_check, TRAIT_RADIMMUNE))
		return FALSE
	if(SSradiation.wearing_rad_protected_clothing(mob_to_check))
		return FALSE
	return ..()

/datum/weather/rad_storm/weather_act_mob(mob/living/victim)
	// NEW: Skip radiation if the mob is inside a shielded body container (morgue, crematorium)
	if(victim.is_in_shielded_bodycontainer())
		return
	SSradiation.irradiate(victim, intensity = rand(1, 5))

/datum/weather/rad_storm/end()
	if(stage == END_STAGE)
		return
	var/started = !!SSweather.radiation_alerts[src]
	var/list/remaining = SSweather.finish_radiation_alert(src, playlist)
	. = ..()
	if(!started)
		return
	if(!length(remaining & SSmapping.levels_by_trait(ZTRAIT_STATION)))
		status_alarm(FALSE)
	var/list/cleared = impacted_z_levels - remaining
	if(!length(cleared))
		return
	priority_announce(
		text = "The radiation threat has passed. Please return to your workplaces.",
		title = "Anomaly Alert",
		sound = SSstation.announcer.get_rand_alert_sound(),
		players = SSweather.get_weather_recipients(cleared),
	)

/datum/weather/rad_storm/proc/status_alarm(active)	//Makes the status displays show the radiation warning for those who missed the announcement.
	if(!length(impacted_z_levels & SSmapping.levels_by_trait(ZTRAIT_STATION)))
		return
	var/datum/radio_frequency/frequency = SSradio.return_frequency(FREQ_STATUS_DISPLAYS)
	if(!frequency)
		return

	var/datum/signal/signal = new
	if (active)
		signal.data["command"] = "alert"
		signal.data["picture_state"] = "radiation"
	else
		signal.data["command"] = "shuttle"

	var/atom/movable/virtualspeaker/virt = new(null)
	frequency.post_signal(virt, signal)
