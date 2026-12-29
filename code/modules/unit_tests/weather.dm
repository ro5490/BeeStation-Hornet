/datum/unit_test/weather_fog_barriers/Run()
	var/datum/weather/fog/fog = allocate(/datum/weather/fog, list(run_loc_floor_bottom_left.z))
	var/turf/open/start = run_loc_floor_bottom_left
	var/turf/open/finish = get_step(start, NORTH)
	var/obj/machinery/door/airlock/door = allocate(/obj/machinery/door/airlock, start)
	door.density = TRUE
	TEST_ASSERT(!fog.can_drift_between(start, finish, list()), "Fog crossed a closed airlock.")
	door.density = FALSE
	var/obj/machinery/door/window/windoor = allocate(/obj/machinery/door/window, finish)
	windoor.dir = SOUTH
	windoor.density = TRUE
	TEST_ASSERT(!fog.can_drift_between(start, finish, list()), "Fog crossed a closed windoor.")
	windoor.density = FALSE
	allocate(/obj/structure/grille, start)
	TEST_ASSERT(fog.can_drift_between(start, finish, list()), "A bare grille stopped fog.")
	var/obj/structure/window/pane = allocate(/obj/structure/window, start)
	pane.dir = EAST
	TEST_ASSERT(!fog.can_drift_between(finish, start, list()), "Fog crossed a window on a grille.")

/datum/unit_test/weather_shared_overlay/Run()
	var/area/room = run_loc_floor_bottom_left.loc
	var/list/levels = list()
	for(var/level in 1 to length(room.turfs_by_zlevel))
		if(length(room.get_turfs_by_zlevel(level)))
			levels += level
	var/datum/weather/snow_storm/first = allocate(/datum/weather/snow_storm, levels)
	var/datum/weather/snow_storm/second = allocate(/datum/weather/snow_storm, levels)
	var/baseline = length(room.overlays)
	first.impacted_areas = list(room)
	second.impacted_areas = list(room)
	first.stage = MAIN_STAGE
	second.stage = MAIN_STAGE
	first.update_areas()
	second.update_areas()
	var/shared = length(room.overlays)
	first.stage = WIND_DOWN_STAGE
	first.update_areas()
	var/distinct = length(room.overlays)
	first.stop_admin_weather()
	var/remaining = length(room.overlays)
	second.stop_admin_weather()
	TEST_ASSERT_EQUAL(shared, baseline + 1, "Identical snowstorms stacked their overlays.")
	TEST_ASSERT_EQUAL(distinct, baseline + 2, "Wind-down removed another storm's active overlay.")
	TEST_ASSERT_EQUAL(remaining, baseline + 1, "Ending one storm removed the other.")
	TEST_ASSERT_EQUAL(length(room.overlays), baseline, "The last storm left a weather overlay behind.")
	TEST_ASSERT(!room.weather_overlays, "The last overlay kept its ownership counts.")

/area/weather_overlay_test

/datum/unit_test/weather_overlay_levels/Run()
	var/area/weather_overlay_test/room = new()
	allocated += room
	var/turf/first = run_loc_floor_bottom_left
	var/turf/second = get_step(first, NORTH)
	room.turfs_by_zlevel = list(list(first), list(second))
	var/mutable_appearance/sprite = mutable_appearance('icons/effects/weather_effects.dmi', "void_storm", AREA_LAYER, AREA_PLANE)
	var/base_area = length(room.overlays)
	var/base_first = length(first.overlays)
	var/base_second = length(second.overlays)
	room.update_weather_overlay(sprite, list(1), 1)
	var/single = length(first.overlays) == base_first + 1 && length(second.overlays) == base_second
	room.update_weather_overlay(sprite, list(1, 2), 1)
	var/shared = length(room.overlays) == base_area + 1 && length(first.overlays) == base_first
	room.update_weather_overlay(sprite, list(1, 2), -1)
	var/restored = length(room.overlays) == base_area && length(first.overlays) == base_first + 1 && length(second.overlays) == base_second
	room.update_weather_overlay(sprite, list(1), -1)
	room.turfs_by_zlevel.Cut()
	TEST_ASSERT(single && shared && restored, "Shared weather changed coverage on the wrong Z level.")
	TEST_ASSERT(!room.weather_overlays && length(first.overlays) == base_first, "Single-level weather survived cleanup.")

/datum/unit_test/weather_ground_overlay/Run()
	var/area/weather_overlay_test/room = new()
	allocated += room
	var/turf/first = run_loc_floor_bottom_left
	var/turf/second = get_step(first, NORTH)
	room.turfs_by_zlevel = list(list(first), list(second))
	var/base_first = length(first.overlays)
	var/base_second = length(second.overlays)
	var/datum/weather/snow_storm/all_floors = allocate(/datum/weather/snow_storm, list(first.z))
	var/datum/weather/snow_storm/one_floor = allocate(/datum/weather/snow_storm, list(first.z))
	all_floors.impacted_areas = list(room)
	all_floors.impacted_z_levels = list(1, 2)
	one_floor.impacted_areas = list(room)
	one_floor.impacted_z_levels = list(1)
	all_floors.set_ground_snow(215)
	one_floor.set_ground_snow(215)
	var/shared = length(first.overlays) == base_first + 1 && length(second.overlays) == base_second + 1
	all_floors.melt_snow()
	var/isolated = length(first.overlays) == base_first + 1 && length(second.overlays) == base_second
	one_floor.melt_snow()
	room.turfs_by_zlevel.Cut()
	TEST_ASSERT(shared && isolated, "Overlapping ground snow changed coverage on the wrong level.")
	TEST_ASSERT(!room.weather_overlays && length(first.overlays) == base_first, "Ground snow survived the last melt.")

/datum/unit_test/weather_rain_stop/Run()
	var/datum/weather/acid_rain/rain = allocate(/datum/weather/acid_rain, list(run_loc_floor_bottom_left.z))
	rain.impacted_areas.Cut()
	rain.stage = STARTUP_STAGE
	rain.weather_duration = 1 MINUTES
	rain.start()
	var/scheduled = rain.rain_loop_timer && rain.rain_outro_timer
	rain.stop_admin_weather()
	TEST_ASSERT(scheduled, "Rain audio transitions were not scheduled.")
	TEST_ASSERT(!rain.rain_track && !rain.rain_loop_timer && !rain.rain_outro_timer, "Rain audio survived interruption.")
	TEST_ASSERT_EQUAL(rain.stage, END_STAGE, "Rain survived interruption.")

/datum/unit_test/weather_freezing_fog/Run()
	var/turf/open/floor/tile = run_loc_floor_bottom_left
	var/datum/weather/fog/freezing/fog = allocate(/datum/weather/fog/freezing, list(tile.z))
	fog.impacted_areas = list(tile.loc)
	fog.start_cooling()
	fog.affected_floors = list(tile)
	var/original = tile.air.temperature
	tile.air.temperature = T0C - 1
	fog.cool_air()
	var/cooled = tile.air.temperature
	fog.resetting = TRUE
	fog.begin_recovery(1 MINUTES)
	var/restored = tile.air.temperature
	tile.air.temperature = original
	TEST_ASSERT_EQUAL(cooled, T0C - 2, "Freezing fog failed to respect the temperature limit.")
	TEST_ASSERT_EQUAL(restored, min(T20C, original), "Weather reset did not restore the air.")

/datum/unit_test/weather_acid_damage_limit/Run()
	var/mob/living/carbon/human/target = allocate(/mob/living/carbon/human/consistent)
	var/obj/item/bodypart/chest = target.get_bodypart(BODY_ZONE_CHEST)
	var/limit = target.health - 2
	target.apply_damage(8, BURN, chest, bodypart_health_floor = limit)
	TEST_ASSERT_EQUAL(target.health, limit, "Capped acid damage exceeded its health limit.")
	target.apply_damage(8, BURN, chest)
	TEST_ASSERT(target.health < limit, "The acid damage limit affected an unrelated hit.")

/datum/unit_test/weather_audio_channels/Run()
	var/list/channels = list()
	for(var/datum/looping_sound/track as anything in list(/datum/looping_sound/active_outside_ashstorm, /datum/looping_sound/rad_alert_inside, /datum/looping_sound/void_loop))
		channels |= track::sound_channel
	for(var/datum/weather/event as anything in list(/datum/weather/acid_rain, /datum/weather/snow_storm, /datum/weather/void_storm))
		channels |= event::weather_channel
	TEST_ASSERT_EQUAL(length(channels), 6, "Different weather tracks share a sound channel.")
	for(var/channel in channels)
		TEST_ASSERT(channel > CHANNEL_HIGHEST_AVAILABLE && channel <= CHANNEL_WEATHER, "Weather channel is outside the reserved range.")

/datum/unit_test/weather_replacement/Run()
	var/level = run_loc_floor_bottom_left.z
	var/datum/weather/first = SSweather.run_admin_weather(/datum/weather/floor_is_lava, level, TRUE, announce_weather = FALSE)
	var/datum/weather/second = SSweather.run_admin_weather(/datum/weather/fog/light, level, TRUE, announce_weather = FALSE, multi_weather = TRUE)
	var/overlap = (first in SSweather.processing) && (second in SSweather.processing)
	var/datum/weather/third = SSweather.run_admin_weather(/datum/weather/fog/heavy, level, TRUE, announce_weather = FALSE, multi_weather = TRUE)
	var/fog_replaced = (first in SSweather.processing) && second?.stage == END_STAGE && (third in SSweather.processing)
	var/datum/weather/final_event = SSweather.run_admin_weather(/datum/weather/floor_is_lava, level, TRUE, announce_weather = FALSE)
	var/replaced = first?.stage == END_STAGE && third?.stage == END_STAGE && (final_event in SSweather.processing)
	for(var/datum/weather/event in list(first, second, third, final_event))
		event.stop_admin_weather()
		qdel(event)
	TEST_ASSERT(overlap, "Multi-weather stopped an unrelated event.")
	TEST_ASSERT(fog_replaced, "Multi-weather failed to replace only the previous fog.")
	TEST_ASSERT(replaced, "Default Run Weather left another event running.")

/datum/unit_test/weather_fog_replacement/Run()
	var/level = run_loc_floor_bottom_left.z
	var/datum/weather/first = SSweather.run_admin_weather(/datum/weather/fog/light, level, TRUE, 30 SECONDS, announce_weather = FALSE)
	var/datum/weather/second = SSweather.run_admin_weather(/datum/weather/fog/heavy, level, TRUE, 40 SECONDS, announce_weather = FALSE)
	var/replaced = first?.stage == END_STAGE && !(first in SSweather.processing) && !(first in SSweather.admin_weather) && !first.transition_timer
	var/started = second?.stage == STARTUP_STAGE && (second in SSweather.processing) && SSweather.default_weather_blocked(level)
	second?.stop_admin_weather()
	first?.stop_admin_weather()
	qdel(first)
	qdel(second)
	TEST_ASSERT(replaced, "A new fog event left the old one running.")
	TEST_ASSERT(started, "Replacement fog did not start or suspend automatic weather.")

/datum/unit_test/weather_fog_looking_out/Run()
	var/turf/origin = run_loc_floor_bottom_left
	var/turf/outside = get_step(origin, NORTH)
	var/datum/weather/fog/fog = allocate(/datum/weather/fog, list(origin.z))
	fog.impacted_areas |= origin.loc
	TEST_ASSERT_EQUAL(fog.eye_coverage(origin), 1, "Full fog didn't obscure the view out.")
	fog.ground_mist = TRUE
	TEST_ASSERT(!fog.eye_coverage(origin), "Floor mist obscured the view out.")
	var/datum/weather/fog/creeping/event = allocate(/datum/weather/fog/creeping, list(origin.z))
	event.impacted_z_levels |= origin.z
	event.drift[origin] = 1
	TEST_ASSERT(!event.eye_coverage(origin), "Unsettled mist obscured the view out.")
	event.settled[origin] = 0.5
	TEST_ASSERT_EQUAL(event.eye_coverage(origin), 0.5, "Settling fog lost its intensity.")
	TEST_ASSERT(!event.eye_coverage(origin, list((origin) = TRUE)), "X-ray sight was obscured.")
	TEST_ASSERT(!event.eye_coverage(outside), "The clear side of the boundary was obscured.")
	var/atom/movable/screen/fullscreen/fog/haze/haze = allocate(/atom/movable/screen/fullscreen/fog/haze)
	haze.update_view_fade(1, TRUE)
	TEST_ASSERT_EQUAL(haze.fade_until, world.time + FOG_VIEW_FADE, "Entering fog didn't start the fade.")
	TEST_ASSERT_EQUAL(haze.fade_fraction(), 0, "Entering fog started at full opacity.")
	haze.fade_until = world.time
	haze.update_view_fade(0, TRUE)
	TEST_ASSERT_EQUAL(haze.fade_fraction(), 1, "Leaving fog started with a clear view.")
	TEST_ASSERT_EQUAL(haze.fade_until, world.time + FOG_VIEW_FADE, "Leaving fog didn't start the fade.")
	haze.fade_until -= 1 SECONDS
	haze.update_view_fade(0, TRUE)
	TEST_ASSERT_EQUAL(haze.fade_until, world.time + FOG_VIEW_FADE - 1 SECONDS, "Movement restarted the fade.")
	var/before_reversal = haze.fade_fraction()
	haze.update_view_fade(1, TRUE)
	TEST_ASSERT(abs(haze.fade_fraction() - before_reversal) < 0.001, "Reversing the fade changed its opacity.")
	TEST_ASSERT_EQUAL(haze.fade_until, world.time + 1 SECONDS, "Re-entering fog didn't reverse the fade.")
	haze.update_view_fade(1, FALSE)
	haze.update_view_fade(0, TRUE)
	TEST_ASSERT(!haze.fade_until, "A remote camera left fog on the player's view.")
	TEST_ASSERT_EQUAL(event.view_coverage(outside, 1), 1, "The view out of full fog was clear.")
	TEST_ASSERT_EQUAL(event.view_coverage(origin, 0), 0.5, "Looking into fog lost the target's coverage.")
	TEST_ASSERT(!event.view_coverage(outside, 1, list((outside) = TRUE)), "X-ray camera coverage was obscured.")

/datum/unit_test/weather_camera_fog/Run()
	var/turf/origin = run_loc_floor_bottom_left
	var/datum/weather/fog/fog = allocate(/datum/weather/fog, list(origin.z))
	var/atom/movable/screen/map_view/camera/feed = allocate(/atom/movable/screen/map_view/camera)
	var/list/tiles = RANGE_TURFS(7, origin)
	for(var/turf/tile as anything in tiles)
		fog.impacted_areas |= tile.loc
	fog.current_density = 1
	for(var/count in list(225, 193, 102, 111, 101, 116, 119, 119))
		feed.vis_contents = tiles.Copy(1, count + 1)
		fog.apply_camera_fog(feed, origin, feed.vis_contents)
		var/covered = 0
		for(var/mutable_appearance/batch as anything in feed.overlays)
			covered += length(batch.overlays)
		TEST_ASSERT_EQUAL(covered, count, "Camera fog dropped or duplicated tiles.")
	var/list/previous = fog.feed_overlays[feed]
	fog.apply_camera_fog(feed, origin, feed.vis_contents)
	TEST_ASSERT(previous && previous == fog.feed_overlays[feed], "Unchanged camera fog rebuilt its overlays.")
	fog.current_density = 0
	fog.apply_camera_fog(feed, origin, feed.vis_contents)
	TEST_ASSERT(!length(feed.overlays), "Camera fog survived cleanup.")

/datum/unit_test/weather_camera_xray/Run()
	var/obj/machinery/camera/camera = allocate(/obj/machinery/camera, run_loc_floor_bottom_left)
	camera.status = TRUE
	camera.upgradeXRay(TRUE)
	var/atom/movable/screen/map_view/camera/feed = allocate(/atom/movable/screen/map_view/camera)
	feed.generate_view("weather_camera_test")
	feed.update_camera_feed(camera, ignore_malf_upgrades = FALSE)
	TEST_ASSERT(feed.last_xray, "X-ray camera lost its upgrade.")
	feed.update_camera_feed(camera)
	TEST_ASSERT(!feed.last_xray && feed.fog_camera?.resolve() == camera, "Camera kept an unavailable X-ray upgrade.")

	feed.vis_contents.Cut()
	feed.next_view_check = 0
	feed.update_camera_feed(camera)
	TEST_ASSERT(length(feed.vis_contents), "Camera refresh failed to repair stale visibility.")
	camera.view_range = 1
	feed.update_camera_feed(camera)
	TEST_ASSERT(length(feed.vis_contents) <= 9 && feed.last_view_range == 1, "Camera range stayed cached.")

/datum/unit_test/weather_cold_limits/Run()
	TEST_ASSERT(weather_suppresses_cold(T0C - 10, T0C - 2), "Light cooling lost its safety margin.")
	TEST_ASSERT(!weather_suppresses_cold(T0C - 11, T0C - 2), "Light cooling masked extreme cold.")
	TEST_ASSERT(weather_suppresses_cold(T0C - 40, T0C - 30), "Heavy snow lost its safety margin.")
	TEST_ASSERT(!weather_suppresses_cold(T0C - 41, T0C - 30), "Heavy snow masked extreme cold.")
	TEST_ASSERT(!weather_suppresses_cold(T0C, null), "Cold warnings stayed disabled after weather.")

	var/area/region = run_loc_floor_bottom_left.loc
	var/datum/weather/snow_storm/storm = allocate(/datum/weather/snow_storm, list(run_loc_floor_bottom_left.z))
	var/datum/weather/fog/freezing/fog = allocate(/datum/weather/fog/freezing, list(run_loc_floor_bottom_left.z))
	var/datum/weather_zone/zone = region.start_weather_cooling(run_loc_floor_bottom_left.z, storm)
	region.start_weather_cooling(run_loc_floor_bottom_left.z, fog)
	TEST_ASSERT_EQUAL(zone.cooling_floor(T20C), storm.minimum_temperature, "Overlapping weather ignored the colder target.")
	var/datum/gas_mixture/immutable/planetary/normal = new
	normal.parse_string_immutable(LAVALAND_DEFAULT_ATMOS)
	var/datum/gas_mixture/immutable/planetary/local_mix = new
	local_mix.parse_string_immutable(LAVALAND_DEFAULT_ATMOS)
	local_mix.initial_temperature = storm.minimum_temperature
	var/key = REF(zone)
	SSair.planetary[key] = normal
	zone.mixes = list((key) = local_mix)
	fog.cooling_zones = list(zone)
	fog.affected_floors = list()
	fog.cool_air()
	var/during = local_mix.initial_temperature
	zone.release(storm)
	fog.batch = 0
	fog.cool_air()
	SSair.planetary -= key
	zone.mixes -= key
	TEST_ASSERT_EQUAL(during, storm.minimum_temperature, "Freezing fog warmed an active snowstorm.")
	TEST_ASSERT(local_mix.initial_temperature > during && local_mix.initial_temperature <= fog.minimum_temperature, "The planetary mix stayed at the snowstorm temperature.")
	TEST_ASSERT_EQUAL(zone.cooling_floor(T20C), fog.minimum_temperature, "Ending heavy snow left the wrong planetary target.")
	TEST_ASSERT_EQUAL(zone.cooling_floor(T0C - 50), T0C - 50, "Weather would warm a naturally cold planet.")

/datum/unit_test/weather_rad_overlap/Run()
	var/level = run_loc_floor_bottom_left.z
	var/area/room = run_loc_floor_bottom_left.loc
	var/datum/weather/rad_storm/first = allocate(/datum/weather/rad_storm, list(level))
	var/datum/weather/rad_storm/second = allocate(/datum/weather/rad_storm, list(level))
	SSweather.start_radiation_alert(first, list(level), first.playlist)
	SSweather.start_radiation_alert(second, list(level), second.playlist)
	var/list/remaining = SSweather.finish_radiation_alert(first, first.playlist)
	var/still_active = (level in remaining) && GLOB.rad_storm_sounds[room]
	remaining = SSweather.finish_radiation_alert(second, second.playlist)
	TEST_ASSERT(still_active, "Ending one radiation alert silenced another.")
	TEST_ASSERT(!(level in remaining) && !GLOB.rad_storm_sounds[room], "Final radiation alert didn't clear.")

/datum/unit_test/weather_pressure/Run()
	var/turf/open/floor/tile = run_loc_floor_bottom_left
	var/area/region = tile.loc
	var/level = tile.z
	var/other = level == 1 ? 2 : 1
	var/datum/weather/snow_storm/storm = allocate(/datum/weather/snow_storm, list(level))
	var/datum/weather/fog/freezing/fog = allocate(/datum/weather/fog/freezing, list(other))
	var/datum/weather_zone/zone = region.start_weather_cooling(level, storm)
	var/datum/weather_zone/second = region.start_weather_cooling(other, fog)
	zone.temperatures[tile] = T20C
	var/factor = weather_pressure_factor(tile, 243.26, storm.minimum_temperature)
	zone.temperatures[tile] = 243.26
	var/precooled = weather_pressure_factor(tile, 243.26, storm.minimum_temperature)
	zone.release(storm)
	var/isolated = !region.weather_zones?["[level]"] && region.weather_zones?["[other]"] == second
	second.release(fog)
	TEST_ASSERT(isolated, "Stopping snow removed cooling from another level.")
	TEST_ASSERT(81.11 * factor >= ONE_ATMOSPHERE - 20, "Cooling alone triggered a pressure warning.")
	TEST_ASSERT(60 * factor < ONE_ATMOSPHERE - 20, "Snow masked a large pressure loss.")
	TEST_ASSERT_EQUAL(precooled, 1, "Snow compensated for an already cold room.")

/datum/unit_test/weather_schedule/Run()
	var/level = run_loc_floor_bottom_left.z
	var/key = "[level]"
	SSweather.change_default_weather(level, /datum/weather/fog/light, TRUE, TRUE)
	SSweather.start_default_weather(key)
	var/datum/weather/fog/light/event = locate() in SSweather.processing
	var/started = (event?.weather_flags & WEATHER_ENDLESS) && !SSweather.eligible_zlevels[key]
	var/doubled = event?.supply_multiplier == 2
	SSweather.default_overrides[key]["supplies_sent"] = TRUE
	var/datum/weather/manual = SSweather.run_admin_weather(/datum/weather/fog/heavy, level, TRUE, 30 SECONDS, announce_weather = FALSE)
	var/paused = event?.stage == END_STAGE && SSweather.eligible_zlevels[key]
	manual?.stop_admin_weather()
	SSweather.start_default_weather(key)
	var/resumed = SSweather.default_weather_blocked(level)
	event = locate() in SSweather.processing
	var/skipped = event && !event.supply_multiplier
	SSweather.change_default_weather(level, null, null)
	qdel(manual)
	TEST_ASSERT(started, "Continuous weather remained eligible while running.")
	TEST_ASSERT(paused && resumed, "Continuous weather failed to resume after manual weather.")
	TEST_ASSERT(doubled && skipped, "Default weather failed to limit doubled supplies to the first shipment.")

/datum/unit_test/weather_supplies/Run()
	var/level = run_loc_floor_bottom_left.z
	var/datum/weather/acid_rain/rain = allocate(/datum/weather/acid_rain, list(level))
	var/datum/weather/snow_storm/snow = allocate(/datum/weather/snow_storm, list(level))
	for(var/multiplier in 1 to 2)
		var/obj/structure/closet/crate/materials = allocate(/obj/structure/closet/crate)
		var/obj/structure/closet/crate/clothing = allocate(/obj/structure/closet/crate)
		rain.supply_multiplier = multiplier
		snow.supply_multiplier = multiplier
		rain.fill_weather_crate(materials)
		snow.fill_weather_crate(clothing)
		var/obj/item/stack/sheet/plastic/sheets = locate() in materials
		TEST_ASSERT_EQUAL(sheets?.amount, 10 * multiplier, "Incorrect emergency plastic supply.")
		var/coats = 0
		var/boots = 0
		for(var/obj/item/clothing/item in clothing)
			if(istype(item, /obj/item/clothing/suit/hooded/wintercoat))
				coats++
			if(istype(item, /obj/item/clothing/shoes/winterboots))
				boots++
		TEST_ASSERT_EQUAL(coats, 6 * multiplier, "Incorrect emergency coat supply.")
		TEST_ASSERT_EQUAL(boots, coats, "Emergency boots and coats did not match.")

/datum/unit_test/proc/weather_test_area(area_type)
	var/area/room = GLOB.areas_by_type[area_type]
	if(!room)
		room = new area_type()
		allocated += room
	return room

/datum/weather_test_path
	var/list/original_links = list()

/datum/weather_test_path/New(...)
	var/turf/previous
	for(var/turf/tile as anything in args)
		original_links[tile] = tile.atmos_adjacent_turfs
		tile.atmos_adjacent_turfs = list()
		if(previous)
			previous.atmos_adjacent_turfs[tile] = TRUE
			tile.atmos_adjacent_turfs[previous] = TRUE
		previous = tile

/datum/weather_test_path/Destroy()
	for(var/turf/tile as anything in original_links)
		tile.atmos_adjacent_turfs = original_links[tile]
	original_links.Cut()
	return ..()

/datum/weather/fog/creeping/proc/seed_test_room(turf/tile, spread = TRUE)
	stage = MAIN_STAGE
	if(spread)
		boundary[tile] = TRUE
	settled[tile] = 1
	drift[tile] = 1

/datum/weather/fog/creeping/proc/simulate_spread(steps, allow_settling = FALSE)
	for(var/i in 1 to steps)
		if(allow_settling)
			next_settle = 0
		spread_fog()

/datum/unit_test/weather_creeping_fog
	var/fog_type = /datum/weather/fog/creeping

/datum/unit_test/weather_creeping_fog/black
	fog_type = /datum/weather/fog/creeping/black

/datum/unit_test/weather_creeping_fog/Run()
	var/turf/open/floor/start = run_loc_floor_bottom_left
	var/turf/open/floor/inlet = get_step(start, NORTH)
	var/turf/open/floor/inside = get_step(inlet, NORTH)
	var/datum/weather/fog/creeping/fog = allocate(fog_type, list(start.z))
	var/obj/machinery/door/airlock/door = allocate(/obj/machinery/door/airlock, inlet)
	var/obj/machinery/atmospherics/components/unary/vent_pump/feed = allocate(/obj/machinery/atmospherics/components/unary/vent_pump/on, start)
	var/obj/machinery/atmospherics/components/unary/vent_pump/local = allocate(/obj/machinery/atmospherics/components/unary/vent_pump, inside)
	feed.on = TRUE
	local.on = FALSE
	fog.seed_test_room(start)
	var/turf/storage = get_step(start, EAST)
	var/obj/machinery/smartfridge/organ/fridge = allocate(/obj/machinery/smartfridge/organ, storage)
	TEST_ASSERT(fog.coverage(storage) == 1 && !fog.drift[storage], "Air-blocking storage was left clear in creeping fog.")
	fridge.set_anchored(FALSE)
	fridge.forceMove(get_step(storage, EAST))
	TEST_ASSERT(!fog.coverage(storage), "Moving the fridge left its former tile covered.")
	allocate(/datum/weather_test_path, start, inlet, inside)
	door.density = TRUE
	local.welded = TRUE
	TEST_ASSERT(fog.sealed_room(inside) && !fog.sealed_room(start), "An airlock failed to separate vents in the same mapped area.")
	door.density = FALSE
	TEST_ASSERT(fog.sealed_room(inside), "Opening the airlock merged separate vent counts.")
	fog.simulate_spread(2)
	TEST_ASSERT(!fog.drift[inside], "Mist entered a sealed room through a shared area.")
	local.welded = FALSE
	door.density = TRUE
	fog.simulate_spread(8)
	var/blocked = !fog.drift[inlet] && !fog.coverage(inside)
	var/covered = fog.coverage(inlet) == 1
	door.density = FALSE
	covered = covered && fog.coverage(inlet) == 1
	fog.spread_fog()
	var/mist = fog.drift[inlet] && fog.coverage(inlet) == 1 && !fog.drift[inside]
	fog.simulate_spread(6, allow_settling = TRUE)
	var/transient = fog.drift[inside] && !fog.coverage(inside)
	door.density = TRUE
	var/previous = fog.drift[inside]
	fog.spread_fog()
	var/lingering = fog.drift[inside] > 0 && fog.drift[inside] < previous
	fog.simulate_spread(7)
	var/cleared = !fog.drift[inlet] && !fog.drift[inside]
	local.on = TRUE
	door.density = FALSE
	fog.simulate_spread(9, allow_settling = TRUE)
	var/initial_density = fog.coverage(inside)
	fog.simulate_spread(5)
	var/filled = initial_density > 0 && initial_density < 1 && fog.coverage(inside) == 1 && fog.coverage(inlet) == 1
	local.on = FALSE
	door.density = TRUE
	fog.spread_fog()
	var/lost_supply = fog.coverage(inside) > 0 && fog.coverage(inside) < 1
	local.on = TRUE
	fog.spread_fog()
	var/restored = fog.coverage(inside) == 1 && !fog.drift_fade_steps[inside]
	fog.stop_admin_weather()
	TEST_ASSERT(covered, "The airlock lost its fog before the next spread step.")
	TEST_ASSERT(blocked && mist, "Creeping fog skipped the closed door or initial mist stage.")
	TEST_ASSERT(transient, "An inactive vent let creeping fog settle.")
	TEST_ASSERT(lingering && cleared, "Isolated mist should fade briefly without an active vent.")
	TEST_ASSERT(lost_supply && restored, "Settled fog failed to fade and recover with the air supply.")
	TEST_ASSERT(filled, "Sustained mist did not settle into fog.")
	TEST_ASSERT(!length(fog.drift) && !length(fog.settled) && !length(fog.mist_bounds), "Creeping fog survived cancellation.")

/datum/unit_test/weather_vent_reclamation
	var/fog_type = /datum/weather/fog/creeping

/datum/unit_test/weather_vent_reclamation/black
	fog_type = /datum/weather/fog/creeping/black

/datum/unit_test/weather_vent_reclamation/Run()
	var/turf/open/floor/tile = run_loc_floor_bottom_left
	var/datum/weather/fog/creeping/fog = allocate(fog_type, list(tile.z))
	var/obj/machinery/atmospherics/components/unary/vent_pump/vent = allocate(/obj/machinery/atmospherics/components/unary/vent_pump, tile)
	var/obj/machinery/atmospherics/components/unary/vent_scrubber/scrubber = allocate(/obj/machinery/atmospherics/components/unary/vent_scrubber, tile)
	fog.seed_test_room(tile, spread = FALSE)
	vent.on = TRUE
	scrubber.welded = TRUE
	fog.spread_fog()
	var/ignored_scrubber = fog.coverage(tile) == 1
	var/obj/machinery/atmospherics/components/unary/vent_pump/second = allocate(/obj/machinery/atmospherics/components/unary/vent_pump, get_step(tile, NORTH))
	second.on = TRUE
	allocate(/datum/weather_test_path, second.loc, tile, get_step(tile, EAST))
	vent.welded = TRUE
	fog.spread_fog()
	var/still_fed = !fog.sealed_room(tile) && fog.coverage(tile) == 1
	second.welded = TRUE
	fog.spread_fog()
	var/fading = fog.coverage(tile) > 0 && fog.coverage(tile) < 1
	fog.simulate_spread(29)
	var/cleared = !fog.coverage(tile) && !fog.drift[tile] && fog.sealed_room(tile)
	vent.welded = FALSE
	var/reopened = !fog.sealed_room(tile)
	fog.stop_admin_weather()
	TEST_ASSERT(ignored_scrubber, "Welding a scrubber affected creeping fog.")
	TEST_ASSERT(still_fed, "Welding one of two vents cleared the room.")
	TEST_ASSERT(fading && cleared, "Welding all vents failed to gradually clear the room.")
	TEST_ASSERT(reopened, "Unwelding a vent left the room protected.")

/datum/unit_test/weather_creeping_fog_venting
	var/fog_type = /datum/weather/fog/creeping

/datum/unit_test/weather_creeping_fog_venting/black
	fog_type = /datum/weather/fog/creeping/black

/datum/unit_test/weather_creeping_fog_venting/Run()
	var/turf/open/floor/room = run_loc_floor_bottom_left
	var/turf/open/floor/threshold = get_step(room, NORTH)
	var/turf/open/floor/outside = get_step(threshold, NORTH)
	var/datum/weather/fog/creeping/fog = allocate(fog_type, list(room.z))
	var/obj/machinery/door/airlock/door = allocate(/obj/machinery/door/airlock, threshold)
	var/obj/machinery/atmospherics/components/unary/vent_pump/feed = allocate(/obj/machinery/atmospherics/components/unary/vent_pump/on, room)
	feed.on = TRUE
	allocate(/datum/weather_test_path, room, threshold, outside)
	var/datum/gas_mixture/original = outside.air
	outside.air = new
	fog.seed_test_room(room, spread = FALSE)
	door.locked = TRUE
	door.density = TRUE
	fog.spread_fog()
	var/protected = fog.coverage(room) == 1
	door.density = FALSE
	fog.spread_fog()
	var/fading = fog.coverage(room) > 0 && fog.coverage(room) < 1
	fog.simulate_spread(29)
	var/cleared = !fog.drift[room] && !fog.coverage(room)
	outside.air = original
	var/repressurized = !fog.trace_air_path(room, list(), list())
	fog.stop_admin_weather()
	TEST_ASSERT(protected, "Creeping fog escaped through a closed airlock.")
	TEST_ASSERT(fading && cleared, "A bolted-open airlock failed to vent creeping fog.")
	TEST_ASSERT(repressurized, "A repressurized room stayed immune to creeping fog.")

/datum/unit_test/weather_creeping_maintenance
	var/fog_type = /datum/weather/fog/creeping

/datum/unit_test/weather_creeping_maintenance/black
	fog_type = /datum/weather/fog/creeping/black

/datum/unit_test/weather_creeping_maintenance/Run()
	var/turf/open/floor/first = run_loc_floor_bottom_left
	var/turf/open/floor/tunnel = get_step(first, NORTH)
	var/turf/open/floor/second = get_step(tunnel, NORTH)
	var/area/original = tunnel.loc
	var/area/maintenance = weather_test_area(/area/station/maintenance/port)
	tunnel.change_area(original, maintenance)
	var/obj/machinery/atmospherics/components/unary/vent_pump/left = allocate(/obj/machinery/atmospherics/components/unary/vent_pump/on, first)
	var/obj/machinery/atmospherics/components/unary/vent_pump/right = allocate(/obj/machinery/atmospherics/components/unary/vent_pump/on, second)
	var/datum/weather/fog/creeping/fog = allocate(fog_type, list(first.z))
	allocate(/datum/weather_test_path, first, tunnel, second)
	fog.seed_test_room(first)
	fog.simulate_spread(10, allow_settling = TRUE)
	var/spread = fog.coverage(tunnel) && fog.coverage(second)
	left.on = FALSE
	fog.spread_fog()
	var/held = fog.coverage(tunnel) == 1
	right.on = FALSE
	fog.spread_fog()
	var/fading = fog.coverage(tunnel) > 0 && fog.coverage(tunnel) < 1
	fog.simulate_spread(29)
	var/cleared = !fog.coverage(tunnel) && !fog.drift[tunnel]
	left.on = TRUE
	fog.settled[first] = TRUE
	fog.drift[first] = 1
	fog.settled[tunnel] = TRUE
	fog.drift[tunnel] = 1
	var/datum/gas_mixture/original_air = tunnel.air
	tunnel.air = new
	fog.spread_fog()
	var/vented = fog.coverage(tunnel) < 1
	tunnel.air = original_air
	fog.stop_admin_weather()
	tunnel.change_area(maintenance, original)
	TEST_ASSERT(spread, "Ventless maintenance failed to fill and spread fog.")
	TEST_ASSERT(held, "Maintenance lost fog with a second active feed.")
	TEST_ASSERT(fading && cleared, "Maintenance sustained fog after losing both feeds.")
	TEST_ASSERT(vented, "Depressurized maintenance held fog.")

/datum/unit_test/weather_creeping_startup/Run()
	var/turf/open/floor/tile = run_loc_floor_bottom_left
	var/obj/machinery/atmospherics/components/unary/vent_pump/vent = allocate(/obj/machinery/atmospherics/components/unary/vent_pump/on, tile)
	var/datum/weather/fog/creeping/fog = allocate(/datum/weather/fog/creeping, list(tile.z))
	fog.sources = list()
	fog.sources[tile] = WEAKREF(vent)
	fog.stage = STARTUP_STAGE
	fog.drift[tile] = 0.6
	fog.drift_fade_steps[tile] = 3
	fog.advisory_due["[tile.z]"] = world.time + 30 SECONDS
	vent.welded = TRUE
	fog.spread_fog()
	var/fading = fog.drift[tile] > 0 && fog.drift[tile] < 0.6
	TEST_ASSERT(fog.sealed_levels["[tile.z]"] && !length(fog.advisory_due), "A sealed source kept its pending advisory.")
	vent.welded = FALSE
	fog.simulate_spread(2)
	TEST_ASSERT(fading && fog.stage == END_STAGE, "Sealing a vent during startup failed to fade the mist.")

/datum/unit_test/weather_creeping_hint/Run()
	var/turf/tile = run_loc_floor_bottom_left
	var/key = "[tile.z]"
	var/datum/weather/fog/creeping/fog = allocate(/datum/weather/fog/creeping, list(tile.z))
	fog.hint_due[key] = world.time + 1
	fog.suspected_areas[key] = list("Bridge", "Chapel", "Library")
	fog.record_spread(tile)
	TEST_ASSERT(length(fog.suspected_areas[key]) == 3, "The location hint was sent early.")
	fog.hint_due[key] = world.time
	fog.record_spread(tile)
	TEST_ASSERT(!fog.suspected_areas[key] && !fog.hint_due[key], "The location hint was never released.")

/datum/unit_test/weather_creeping_hallway
	var/fog_type = /datum/weather/fog/creeping

/datum/unit_test/weather_creeping_hallway/black
	fog_type = /datum/weather/fog/creeping/black

/datum/unit_test/weather_creeping_hallway/Run()
	var/turf/open/floor/bar = run_loc_floor_bottom_left
	var/turf/open/floor/hall = get_step(bar, NORTH)
	var/turf/open/floor/threshold = get_step(hall, NORTH)
	var/turf/open/floor/medical = get_step(threshold, NORTH)
	var/area/original = hall.loc
	var/area/corridor = weather_test_area(/area/station/hallway/primary/aft)
	hall.change_area(original, corridor)
	var/datum/weather/fog/creeping/fog = allocate(fog_type, list(bar.z))
	allocate(/obj/machinery/atmospherics/components/unary/vent_pump/on, bar)
	var/obj/machinery/atmospherics/components/unary/vent_pump/hall_vent = allocate(/obj/machinery/atmospherics/components/unary/vent_pump/on, hall)
	allocate(/obj/machinery/atmospherics/components/unary/vent_pump/on, medical)
	var/obj/machinery/door/airlock/door = allocate(/obj/machinery/door/airlock, threshold)
	allocate(/datum/weather_test_path, bar, hall, threshold, medical)
	fog.seed_test_room(bar)
	door.density = TRUE
	fog.simulate_spread(2)
	var/blocked = fog.drift[hall] && !fog.drift[threshold] && !fog.drift[medical]
	door.density = FALSE
	fog.spread_fog()
	var/entered = fog.drift[threshold] && !fog.drift[medical]
	fog.spread_fog()
	var/crossed = fog.drift[medical] && !fog.settled[medical] && fog.drift[hall] < 1 && !fog.settled[hall]
	door.density = TRUE
	var/previous = fog.drift[medical]
	fog.simulate_spread(32)
	var/lingering = fog.drift[medical] > 0 && fog.drift[medical] < previous && !fog.settled[medical]
	door.density = FALSE
	fog.simulate_spread(3)
	var/resumed = fog.drift[medical] > previous
	fog.simulate_spread(12, allow_settling = TRUE)
	var/filled = fog.settled[medical] == 1
	fog.stop_admin_weather()
	qdel(hall_vent)
	var/vent_removed = !(hall_vent in corridor.air_vents)
	hall.change_area(corridor, original)
	TEST_ASSERT(vent_removed, "The hallway vent stayed registered after deletion.")
	TEST_ASSERT(blocked, "Mist crossed a closed hallway airlock.")
	TEST_ASSERT(entered, "Mist skipped the threshold during a short airlock cycle.")
	TEST_ASSERT(filled, "Mist failed to fill Medical through a sustained open airlock.")
	TEST_ASSERT(lingering && resumed, "Reopening an airlock failed to build on lingering mist.")
	TEST_ASSERT(crossed, "Mist waited for a supplied hallway to fill before crossing into the next room.")
