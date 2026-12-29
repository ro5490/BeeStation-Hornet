/mob/dead/observer/var/full_fog_view = FALSE

/mob/dead/observer/verb/toggle_fog_view()
	set name = "Toggle Fog View"
	set category = "Ghost"
	set desc = "Switch between floor mist and the full fog effects living players see."

	full_fog_view = !full_fog_view
	for(var/datum/weather/fog/event in SSweather.processing)
		if(event.viewers_in_fog[src])
			event.refresh_view(src)
	to_chat(src, span_notice(full_fog_view ? "You now see the full fog effects." : "You now only see the floor mist."))

/datum/weather/fog/proc/on_viewer_changed(mob/viewer)
	SIGNAL_HANDLER
	refresh_view(viewer)

/datum/weather/fog/proc/refresh_view(mob/viewer)
	if(!update_viewer_fog(viewer, current_density) && viewer.screens["fog_[REF(src)]"])
		clear_fog(viewer)

/datum/weather/fog/proc/untrack_viewer(mob/viewer)
	if(QDELETED(viewer))
		return
	UnregisterSignal(viewer, list(COMSIG_MOVABLE_MOVED, COMSIG_MOB_UPDATE_SIGHT, COMSIG_MOB_SET_MOB_EYE))
	clear_fog(viewer)

/datum/weather/fog/proc/clear_fog(mob/viewer, keep_mist = FALSE)
	if(QDELETED(viewer))
		return
	if(!keep_mist)
		viewer.clear_fullscreen("fog_[REF(src)]", FALSE)
	viewer.clear_fullscreen("shadow_[REF(src)]", FALSE)
	viewer.clear_fullscreen("floor_fog_[REF(src)]", FALSE)
	viewer.clear_fullscreen("fog_blur_[REF(src)]", FALSE)
	if(light_absorption)
		viewer.clear_fullscreen("fog_darkness_[REF(src)]", FALSE)
	viewer.clear_fullscreen("fog_mask_[REF(src)]", FALSE)
	viewer.clear_fullscreen("fog_relay_[REF(src)]", FALSE)
	viewer.clear_fullscreen("fog_sprites_[REF(src)]", FALSE)

/datum/weather/fog/proc/can_see_through_fog(mob/viewer)
	if(isobserver(viewer))
		var/mob/dead/observer/ghost = viewer
		return !ghost.full_fog_view
	if(HAS_TRAIT(viewer, TRAIT_XRAY_VISION))
		return TRUE
	if(iscyborg(viewer))
		var/mob/living/silicon/robot/borg = viewer
		return !!(borg.sight_mode & BORGXRAY)
	if(!iscarbon(viewer))
		return FALSE
	var/mob/living/carbon/wearer = viewer
	var/obj/item/clothing/glasses/glasses = wearer.glasses
	var/obj/item/organ/eyes/eyes = wearer.get_organ_slot(ORGAN_SLOT_EYES)
	var/xray_flags = SEE_TURFS | SEE_MOBS | SEE_OBJS
	return (glasses?.vision_flags & xray_flags) == xray_flags || (eyes?.sight_flags & xray_flags) == xray_flags

/datum/weather/fog/proc/nearby_mist_tiles(turf/center, list/dimensions)
	var/list/chunks = mist_bounds["[center.z]"]
	if(!chunks)
		return
	var/radius_x = round(dimensions[1] / 2) + 2
	var/radius_y = round(dimensions[2] / 2) + 2
	var/left = max(center.x - radius_x, 1)
	var/bottom = max(center.y - radius_y, 1)
	var/right = min(center.x + radius_x, world.maxx)
	var/top = min(center.y + radius_y, world.maxy)
	var/list/tiles = list()
	for(var/x = FLOOR(left - 1, FOG_CHUNK_SIZE), x <= right + 1, x += FOG_CHUNK_SIZE)
		for(var/y = FLOOR(bottom - 1, FOG_CHUNK_SIZE), y <= top + 1, y += FOG_CHUNK_SIZE)
			var/list/bounds = chunks["[x],[y]"]
			if(!bounds || bounds[1] > right + 1 || bounds[2] > top + 1 || bounds[3] < left - 1 || bounds[4] < bottom - 1)
				continue
			tiles |= block(max(left, bounds[1] - 1), max(bottom, bounds[2] - 1), center.z, min(right, bounds[3] + 1), min(top, bounds[4] + 1), center.z)
	return tiles

/datum/weather/fog/proc/eye_coverage(turf/origin, list/xray_tiles)
	if(!origin || ground_mist || xray_tiles?[origin] || !(origin.z in impacted_z_levels))
		return 0
	if(settled)
		return settled[origin] || 0
	return (origin.loc in impacted_areas) ? 1 : 0

/datum/weather/fog/proc/view_coverage(turf/tile, eye_fog, list/xray_tiles)
	if(xray_tiles?[tile])
		return 0
	if(eye_fog >= 1)
		return 1
	return max(eye_fog, coverage(tile))

/datum/weather/fog/proc/update_viewer_fog(mob/viewer, density)
	if(!viewer.client || (viewer.stat == DEAD && !isobserver(viewer)))
		return
	var/atom/eye = viewer.client.eye
	var/obj/machinery/camera/direct_camera = istype(eye, /obj/machinery/camera) ? eye : null
	var/mob/camera/ai_eye/camera_eye = isaicamera(eye) ? eye : null
	var/camera_view = camera_eye || direct_camera
	var/floor_only = (camera_view && !isobserver(viewer)) ? !!(direct_camera?.isXRay() && direct_camera.can_use()) : can_see_through_fog(viewer)
	if(floor_only && !length(drift))
		return
	var/fog_key = "fog_[REF(src)]"
	var/shadow_key = "shadow_[REF(src)]"
	var/floor_key = "floor_fog_[REF(src)]"
	var/blur_key = "fog_blur_[REF(src)]"
	var/turf/eye_turf = get_turf(eye)
	if(!eye_turf || !(eye_turf.z in impacted_z_levels))
		return
	var/atom/container = (camera_view || isobserver(viewer)) ? eye_turf : viewer
	while(container && !isturf(container) && !recursive_weather_protection_check(container))
		container = container.loc
	if(!isturf(container))
		return
	var/list/dimensions = getviewsize(viewer.client.view)
	var/size = "[dimensions[1] + 4]x[dimensions[2] + 4]"
	var/list/scene
	var/list/tiles
	var/list/xray_tiles = camera_eye?.fog_xray_tiles()
	var/eye_fog = floor_only ? 0 : eye_coverage(eye_turf, xray_tiles)
	var/atom/movable/screen/fullscreen/fog/haze/haze = viewer.screens[fog_key]
	var/allow_fade = !camera_view && !floor_only
	var/fading = allow_fade && !eye_fog && haze && (haze.inside_fog || haze.fade_until > world.time)
	if(camera_eye)
		scene = range(size, eye)
		if(camera_eye.use_static)
			tiles = list()
			for(var/datum/camerachunk/chunk as anything in camera_eye.visibleCameraChunks)
				tiles += chunk.visibleTurfs & scene
	else if(direct_camera)
		scene = direct_camera.can_see()
	else if(mist_bounds && !eye_fog && !fading)
		tiles = nearby_mist_tiles(eye_turf, dimensions)
		if(!length(tiles))
			return
	else
		scene = view(size, eye)
	var/list/affected = list()
	var/list/clear_drift
	var/list/visible_tiles = isnull(tiles) ? scene : tiles
	for(var/turf/tile in visible_tiles)
		var/amount = floor_only ? 0 : view_coverage(tile, eye_fog, xray_tiles)
		if(amount)
			affected[tile] = amount
		else if(drift[tile])
			LAZYSET(clear_drift, tile, drift[tile])
	if(!length(affected) && !fading)
		if(!length(clear_drift))
			return
		floor_only = TRUE
		affected = clear_drift
	var/new_view = !haze
	haze = viewer.overlay_fullscreen(fog_key, /atom/movable/screen/fullscreen/fog/haze)
	haze.update_view_fade(eye_fog, allow_fade)
	if(haze.floor_only != floor_only)
		new_view = TRUE
		haze.next_detail_update = 0
		if(floor_only)
			clear_fog(viewer, keep_mist = TRUE)
			haze.update_tiles(list())
			LAZYREMOVE(viewer.client.fog_limits, haze)
			viewer.client.update_fog_hover(viewer.client.hovered_atom)
		haze.floor_only = floor_only
	haze.xray_tiles = xray_tiles
	if(floor_only)
		haze.alpha = 0
		haze.update_mist(viewer, density, affected, scene, src)
		return TRUE
	if(isnull(scene))
		scene = view(size, eye)
	var/atom/movable/screen/fullscreen/fog_mask/mask = viewer.overlay_fullscreen("fog_mask_[REF(src)]", /atom/movable/screen/fullscreen/fog_mask)
	viewer.overlay_fullscreen("fog_sprites_[REF(src)]", /atom/movable/screen/fullscreen/fog_mask/sprites)
	var/atom/movable/screen/fullscreen/fog_sprite_relay/relay = viewer.overlay_fullscreen(
		"fog_relay_[REF(src)]",
		/atom/movable/screen/fullscreen/fog_sprite_relay,
	)
	relay.screen_loc = viewer.client.byond_version > 515 ? "1,1" : "CENTER"
	haze.update_mist(viewer, density, affected, scene, src, clear_drift)
	var/atom/movable/screen/fullscreen/shadow = viewer.overlay_fullscreen(shadow_key, /atom/movable/screen/fullscreen/fog/shadow)
	var/atom/movable/screen/fullscreen/ground = viewer.overlay_fullscreen(floor_key, /atom/movable/screen/fullscreen/fog/shadow/ground)
	var/list/effects = list(haze, shadow, ground, relay)
	var/atom/movable/screen/plane_master/plate = viewer.hud_used?.get_plane_master(RENDER_PLANE_GAME)
	var/atom/movable/screen/fullscreen/fog_detail/detail = viewer.screens[blur_key]
	var/fade_time = haze.fade_until - world.time
	var/show_detail = affected[eye_turf] && !ground_mist && plate?.render_target
	if(show_detail && !viewer.client.prefs.read_player_preference(/datum/preference/toggle/low_graphics_quality))
		var/new_detail = !detail
		detail = viewer.overlay_fullscreen(blur_key, /atom/movable/screen/fullscreen/fog_detail)
		detail.setup(plate, viewer.client, fog_state)
		if(new_detail && fade_time > 0)
			detail.alpha = 0
		effects += detail
	else if(detail)
		if(fading && fade_time > 0)
			if(detail.alpha)
				animate(detail, alpha = 0, time = fade_time)
		else
			viewer.clear_fullscreen(blur_key, FALSE)
	var/local_density = density * bank_density(eye_turf)
	var/strength = ground_mist ? local_density * 0.22 : local_density
	if(light_absorption)
		var/atom/movable/screen/fullscreen/darkness = viewer.overlay_fullscreen("fog_darkness_[REF(src)]", /atom/movable/screen/fullscreen/fog_sprite_relay/darkness)
		darkness.screen_loc = relay.screen_loc
		darkness.alpha = round(190 * light_absorption * strength)
	for(var/atom/movable/screen/effect as anything in effects)
		if(istype(effect, /atom/movable/screen/fullscreen/fog))
			effect.icon_state = effect == haze ? fog_state : "[fog_state]_shadow"
		if(effect == haze)
			effect.color = tint
		if(!effect.get_filter("coverage"))
			effect.add_filter("coverage", 10, alpha_mask_filter(render_source = mask.render_target))
		if(effect == relay)
			continue
		var/peak = effect == ground && fog_state != "heavy" ? 205 : 255
		var/opacity = round(peak * strength * (effect == detail ? affected[eye_turf] : 1))
		if(effect == detail && fade_time > 0)
			if(effect.alpha != opacity)
				animate(effect, alpha = opacity, time = fade_time)
		else if(new_view || effect == detail)
			effect.alpha = opacity
		else if(effect.alpha != opacity)
			animate(effect, alpha = opacity, time = 1 SECONDS, flags = ANIMATION_END_NOW)
	return TRUE

/client/var/list/fog_limits
/client/var/fog_hover_text
/client/var/fog_status_text
/client/var/fog_blocked_popup = FALSE

/client/proc/fog_limit(turf/target)
	var/limit = INFINITY
	for(var/atom/movable/screen/fullscreen/fog/haze/haze as anything in fog_limits) // If fog overlaps, go with the shortest range for identifying people.
		limit = min(limit, target ? haze.limit_at(target) : fog_limits[haze])
	return limit

/client/proc/fog_sound_multiplier(distance, sound_file)
	var/limit = fog_limit()
	var/obscurity = clamp((distance - 2) / limit, 0, 1) * min(1, 5 / limit)
	if(findtext("[sound_file]", "footstep/"))
		return 1 + 0.25 * obscurity
	return 1 - 0.55 * obscurity

/client/proc/fog_description(atom/target)
	if(!length(fog_limits) || !target || target == mob || target.loc == mob || istype(target, /atom/movable/screen))
		return
	var/turf/origin = get_turf(eye)
	var/turf/destination = get_turf(target)
	if(!origin || !destination || origin.z != destination.z)
		return
	var/turf/standing = (isaicamera(eye) || istype(eye, /obj/machinery/camera)) ? origin : get_turf(mob)
	if(standing && standing.z == destination.z && get_dist(standing, destination) <= 1)
		return
	var/limit = fog_limit(destination)
	var/distance = get_dist_euclidean(origin, destination)
	if(distance < limit)
		return
	if(distance >= limit + 2)
		return "You can't make anything out through the fog."
	if(distance >= limit + 1)
		return "You can barely make out a shape in the fog."
	if(ismob(target))
		return "You can see a figure in the fog, but can't tell who, or what it is."
	if(isitem(target))
		return "You can see a small object in the fog, but can't identify it."
	return "Only a vague outline is visible through the fog."

/client/proc/update_fog_hover(atom/target)
	var/description = fog_description(target)
	// Right-clicking lists what's on the tile, so hide the menu without blocking normal clicks.
	if(description && show_popup_menus)
		show_popup_menus = FALSE
		fog_blocked_popup = TRUE
	else if(!description && fog_blocked_popup)
		fog_blocked_popup = FALSE
		if(!istype(click_intercept, /datum/buildmode) && !istype(target, /atom/movable/screen/fullscreen/blind_context_disable))
			show_popup_menus = TRUE

	if(description != fog_hover_text)
		fog_hover_text = description
		if(target == hovered_atom)
			mob?.refresh_self_screentips()

	var/filter_status = FALSE
	for(var/atom/movable/screen/fullscreen/fog/haze/haze as anything in fog_limits)
		if(haze.weather && !haze.weather.ground_mist)
			filter_status = TRUE
			break
	if(!filter_status)
		if(!isnull(fog_status_text))
			fog_status_text = null
			winset(src, "status_bar", "is-visible=false")
			winset(src, "status_bar_wide", "text=\"\"")
			update_status_bar(prefs.read_player_preference(/datum/preference/toggle/fullscreen))
		return

	var/status_text = description ? description : (target?.name || "")
	if(status_text == fog_status_text && !isnull(fog_status_text))
		return
	var/fullscreen = prefs.read_player_preference(/datum/preference/toggle/fullscreen)
	var/first_update = isnull(fog_status_text)
	fog_status_text = status_text
	if(first_update)
		update_status_bar(fullscreen)
	else if(fullscreen)
		winset(src, "status_bar", list("text" = status_text, "is-visible" = length(status_text) ? "true" : "false"))
	else
		winset(src, "status_bar_wide", list("text" = status_text))
