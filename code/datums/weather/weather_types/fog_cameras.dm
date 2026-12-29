/datum/weather/fog/proc/on_camera_moved(mob/camera/ai_eye/eye)
	SIGNAL_HANDLER
	var/mob/viewer = camera_eyes[eye]
	if(viewer?.client?.eye == eye)
		refresh_view(viewer)

/mob/camera/ai_eye/proc/fog_xray_tiles()
	var/list/checked = list()
	var/list/clear_tiles
	for(var/datum/camerachunk/chunk as anything in visibleCameraChunks)
		for(var/obj/machinery/camera/camera as anything in chunk.cameras)
			if(checked[camera] || !camera.isXRay())
				continue
			checked[camera] = TRUE
			var/turf/origin = get_turf(camera)
			if(!origin || origin.z != z || !camera.can_use())
				continue
			if(!clear_tiles)
				clear_tiles = list()
			for(var/turf/tile as anything in RANGE_TURFS(camera.view_range, origin))
				clear_tiles[tile] = TRUE
	return clear_tiles

/atom/movable/screen/map_view/camera/proc/refresh_camera_fog()
	for(var/datum/weather/fog/event in SSweather.processing)
		if(fog_origin && (fog_origin.z in event.impacted_z_levels))
			event.apply_camera_fog(src, fog_origin, vis_contents)
		else if(event.feed_overlays[src])
			cut_overlay(event.feed_overlays[src])
			event.feed_overlays -= src
			event.feed_veils -= src

/datum/weather/fog/proc/update_camera_feeds()
	var/list/active = list()
	for(var/atom/movable/screen/map_view/camera/feed as anything in GLOB.active_camera_feeds)
		if(feed.fog_origin && (feed.fog_origin.z in impacted_z_levels))
			active[feed] = TRUE
			apply_camera_fog(feed, feed.fog_origin, feed.vis_contents)
	for(var/mob/living/silicon/ai/ai as anything in GLOB.ai_list)
		if(!ai.client || !ai.multicam_on)
			continue
		for(var/atom/movable/screen/movable/pic_in_pic/ai/panel as anything in ai.multicam_screens)
			var/turf/origin = get_turf(panel.center)
			if(origin && (origin.z in impacted_z_levels) && panel.width && panel.height)
				active[panel] = TRUE
				apply_camera_fog(panel, origin, panel.viewing_turfs)
	for(var/atom/movable/screen/feed as anything in feed_overlays - active)
		if(!QDELETED(feed))
			feed.cut_overlay(feed_overlays[feed])
		feed_overlays -= feed
		feed_veils -= feed

/datum/weather/fog/proc/apply_camera_fog(atom/movable/screen/feed, turf/origin, list/tiles)
	var/floor_only = FALSE
	var/list/xray_tiles
	if(istype(feed, /atom/movable/screen/map_view/camera))
		var/atom/movable/screen/map_view/camera/monitor = feed
		var/obj/machinery/camera/camera = monitor.fog_camera?.resolve()
		floor_only = monitor.last_xray && camera?.can_use()
	else if(istype(feed, /atom/movable/screen/movable/pic_in_pic/ai))
		var/atom/movable/screen/movable/pic_in_pic/ai/panel = feed
		xray_tiles = panel.ai_eye?.fog_xray_tiles()
	var/list/previous = feed_overlays[feed]
	var/list/veils = list()
	if(length(tiles) && current_density > 0 && (!floor_only || length(drift)))
		var/eye_fog = floor_only ? 0 : eye_coverage(origin, xray_tiles)
		var/list/bounds = get_bbox_of_atoms(tiles)
		for(var/turf/tile as anything in tiles)
			var/amount = floor_only ? 0 : view_coverage(tile, eye_fog, xray_tiles)
			var/mist_only = !amount
			if(mist_only)
				amount = drift[tile]
			if(!amount)
				continue
			var/x_offset = (tile.x - bounds[1]) * ICON_SIZE_X
			var/y_offset = (tile.y - bounds[2]) * ICON_SIZE_Y
			if(mist_only || (settled?[tile] && amount < 1 && !drift_fade_steps[tile]))
				var/mist = current_density * mist_strength * sqrt(drift[tile])
				add_camera_veil(veils, x_offset, y_offset, 255 * mist * (mist_only ? 1 : 1 - amount), TRUE)
				if(mist_only)
					continue
			var/density = amount * current_density * bank_density(tile)
			var/distance = get_dist_euclidean(origin, tile)
			var/opacity = ground_mist ? density * 0.18 : density * clamp((distance * density + 1) / identification_limit, 0.15, 1)
			add_camera_veil(veils, x_offset, y_offset, 240 * max(opacity, light_absorption * density), FALSE)
	if(previous)
		if(compare_list(veils, feed_veils[feed]))
			return
		feed.cut_overlay(previous)
	if(!length(veils))
		feed_overlays -= feed
		feed_veils -= feed
		return

	var/list/current = list()
	for(var/index = 1, index <= length(veils), index += MAX_ATOM_OVERLAYS - 1)
		var/mutable_appearance/batch = mutable_appearance(null)
		batch.mouse_opacity = MOUSE_OPACITY_TRANSPARENT
		batch.overlays = veils.Copy(index, min(index + MAX_ATOM_OVERLAYS - 1, length(veils) + 1))
		current += batch
	feed.add_overlay(current)
	feed_overlays[feed] = current
	feed_veils[feed] = veils

/datum/weather/fog/proc/add_camera_veil(list/veils, x_offset, y_offset, opacity, mist_only)
	var/strength = min(255, round(opacity, settled ? 8 : 16))
	if(!strength)
		return
	var/key = "[x_offset]-[y_offset]-[strength]-[mist_only ? 1 : 0]"
	var/mutable_appearance/veil = feed_tiles[key]
	if(!veil)
		if(mist_only)
			veil = create_floor_mist()
		else
			veil = mutable_appearance('icons/effects/alphacolors.dmi', "white", AREA_LAYER, AREA_PLANE)
			veil.color = light_absorption ? tint : BlendRGB("#17212b", tint, 0.18)
		veil.pixel_x = x_offset
		veil.pixel_y = y_offset
		veil.alpha = strength
		veil.mouse_opacity = MOUSE_OPACITY_TRANSPARENT
		if(length(feed_tiles) >= 4096)
			feed_tiles.Cut(1, 513)
		feed_tiles[key] = veil
	veils += veil
