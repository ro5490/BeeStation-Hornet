#define VOID_STORM_FADE_STEPS 32

/datum/weather/void_storm
	weather_channel = CHANNEL_WEATHER_VOID
	name = "void storm"
	advisory_instruction = "Expect extreme cold, oxygen loss and blurred vision."
	desc = "A rare and highly anomalous event often accompanied by unknown entities shredding spacetime continouum. We'd advise you to start running."

	telegraph_message = span_warning("The air chills as shadows gather around you.")
	telegraph_duration = 2 SECONDS
	telegraph_overlay = "void"

	weather_message = span_danger("<i>You feel air around you getting colder... and void's sweet embrace...</i>")
	weather_overlay = "void_storm"
	main_loop = 'sound/weather/static_rift.ogg'
	weather_duration_lower = 1 MINUTES
	weather_duration_upper = 2 MINUTES

	end_overlay = "void"
	end_duration = 10 SECONDS

	area_type = /area
	target_trait = ZTRAIT_VOIDSTORM

	weather_flags = (WEATHER_INDOORS | WEATHER_ENDLESS)

/datum/weather/void_storm/can_get_alert(mob/player)
	if(weather_flags & WEATHER_ENDLESS)
		return get_area(player) in impacted_areas
	return ..()

/datum/weather/void_storm/begin_telegraph()
	. = ..()
	var/windup = telegraph_duration >= WEATHER_ADMIN_WINDUP ? 'sound/weather/static_rift_buildup.ogg' : 'sound/weather/static_rift_start.ogg'
	update_weather_audio(windup, looping = FALSE)
	fade_in_storm(world.time)

/datum/weather/void_storm/proc/fade_in_storm(start_time)
	var/elapsed = world.time - start_time
	if(stage != STARTUP_STAGE || elapsed >= telegraph_duration)
		return
	if(elapsed)
		var/heavy_alpha = round(255 * elapsed / telegraph_duration)
		var/mutable_appearance/light = new(cached_weather_sprite_end)
		var/mutable_appearance/heavy = new(cached_weather_sprite_process)
		light.alpha = 255 - heavy_alpha
		heavy.alpha = heavy_alpha
		cached_weather_sprite_start = mutable_appearance(null, layer = overlay_layer, plane = overlay_plane)
		cached_weather_sprite_start.overlays = list(light, heavy)
		update_areas(impacted_areas)
	var/interval = max(0.2 SECONDS, round(telegraph_duration / VOID_STORM_FADE_STEPS))
	if(elapsed + interval < telegraph_duration)
		addtimer(CALLBACK(src, PROC_REF(fade_in_storm), start_time), interval)

/datum/weather/void_storm/can_weather_act_mob(mob/living/mob_to_check)
	if(IS_HERETIC_OR_MONSTER(mob_to_check))
		return FALSE
	return ..()

/datum/weather/void_storm/weather_act_mob(mob/living/victim)
	var/need_mob_update = victim.adjustFireLoss(1, updating_health = FALSE)
	need_mob_update += victim.adjustOxyLoss(rand(1, 3), updating_health = FALSE)
	if(need_mob_update)
		victim.updatehealth()
	victim.adjust_eye_blur(rand(0 SECONDS, 2 SECONDS))
	victim.adjust_bodytemperature(-30 * TEMPERATURE_DAMAGE_COEFFICIENT)

#undef VOID_STORM_FADE_STEPS
