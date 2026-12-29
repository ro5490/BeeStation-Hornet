#define FOG_SPRITE_PLANE (HIGH_GAME_PLANE - 2)
#define FOG_MASK_PLANE (HIGH_GAME_PLANE - 1)

/atom/movable/screen/fullscreen/fog_mask
	show_when_dead = TRUE
	icon = null
	screen_loc = "CENTER"
	plane = FOG_MASK_PLANE
	appearance_flags = PLANE_MASTER | NO_CLIENT_COLOR
	render_target = "*weather_fog_mask"

/atom/movable/screen/fullscreen/fog_mask/update_for_view(client_view)
	view = client_view

/atom/movable/screen/fullscreen/fog_mask/sprites
	plane = FOG_SPRITE_PLANE
	render_target = "*weather_fog_sprites"

/atom/movable/screen/fullscreen/fog_sprite_relay
	show_when_dead = TRUE
	icon = null
	icon_state = ""
	screen_loc = "1,1"
	render_source = "*weather_fog_sprites"
	layer = FULLSCREEN_LAYER + 0.2
	appearance_flags = NO_CLIENT_COLOR | KEEP_TOGETHER
	mouse_opacity = MOUSE_OPACITY_TRANSPARENT

/atom/movable/screen/fullscreen/fog_sprite_relay/darkness
	render_source = "*weather_fog_mask"
	color = "#000000"
	layer = FULLSCREEN_LAYER - 0.1

/atom/movable/screen/fullscreen/fog
	show_when_dead = TRUE
	icon = 'icons/effects/weather/fog/fog.dmi'
	icon_state = "medium"
	screen_loc = "1,1"
	view = null
	appearance_flags = APPEARANCE_UI & ~PIXEL_SCALE

/atom/movable/screen/fullscreen/fog/update_for_view(client_view)
	if(view == client_view)
		return
	view = client_view
	var/list/dimensions = getviewsize(client_view)
	var/view_width = dimensions[1] * ICON_SIZE_X
	var/view_height = dimensions[2] * ICON_SIZE_Y
	var/static/list/masks = list()
	var/key = "[view_width]x[view_height]"
	var/pixel_scale = 4
	var/icon/mask = masks[key]
	if(!mask)
		mask = icon(initial(icon))
		var/crop_x = max(0, (mask.Width() - view_width / pixel_scale) / 2)
		var/crop_y = max(0, (mask.Height() - view_height / pixel_scale) / 2)
		mask.Crop(1 + crop_x, 1 + crop_y, mask.Width() - crop_x, mask.Height() - crop_y)
		mask.Scale(view_width, view_height)
		masks[key] = mask
	icon = mask

/atom/movable/screen/fullscreen/fog/shadow
	icon_state = "medium_shadow"
	plane = GAME_PLANE
	layer = AREA_LAYER
	blend_mode = BLEND_INSET_OVERLAY

/atom/movable/screen/fullscreen/fog/shadow/ground
	plane = FLOOR_PLANE

/atom/movable/screen/fullscreen/fog_detail
	show_when_dead = TRUE
	icon = null
	icon_state = ""
	layer = FULLSCREEN_LAYER - 0.3
	screen_loc = "1,1"
	view = null
	var/fog_state

/atom/movable/screen/fullscreen/fog_detail/proc/setup(atom/movable/screen/plane_master/plate, client/viewer, state)
	if(render_source == plate.render_target && fog_state == state)
		return
	render_source = plate.render_target
	screen_loc = plate.get_relay_loc(viewer)
	fog_state = state
	view = null
	update_for_view(viewer.view)

/atom/movable/screen/fullscreen/fog_detail/update_for_view(client_view)
	if(!fog_state || view == client_view)
		return
	view = client_view
	var/static/list/masks = list()
	var/key = "[fog_state]-[client_view]"
	var/icon/mask = masks[key]
	if(!mask)
		var/list/size = getviewsize(client_view)
		mask = icon('icons/effects/weather/fog/fog.dmi', fog_state)
		var/x_crop = max(0, (mask.Width() - size[1] * 8) / 2)
		var/y_crop = max(0, (mask.Height() - size[2] * 8) / 2)
		mask.Crop(x_crop + 1, y_crop + 1, mask.Width() - x_crop, mask.Height() - y_crop)
		mask.Scale(mask.Width() * 4, mask.Height() * 4)
		masks[key] = mask
	add_filter("blur", 1, gauss_blur_filter(1.6))
	add_filter("desaturate", 2, color_matrix_filter(color_matrix_saturation(0.15)))
	add_filter("distance", 3, alpha_mask_filter(icon = mask))

/atom/movable/screen/fullscreen/fog/haze
	var/client/recipient
	var/floor_only = FALSE
	var/list/mist_images = list()
	var/datum/weather/fog/weather
	var/density_scale
	var/list/tile_images = list()
	var/list/xray_tiles
	var/next_detail_update = 0
	var/turf/last_eye_turf
	var/eye_fog = 0
	var/fade_until = 0
	var/inside_fog = FALSE

/atom/movable/screen/fullscreen/fog/haze/proc/update_view_fade(amount, allow_fade)
	var/entering = allow_fade && amount > 0
	if(!allow_fade)
		fade_until = 0
	else if(entering != inside_fog)
		var/remaining = max(0, fade_until - world.time)
		fade_until = world.time + FOG_VIEW_FADE - remaining
	inside_fog = entering
	eye_fog = amount

/atom/movable/screen/fullscreen/fog/haze/Destroy()
	remove_mist()
	return ..()

/atom/movable/screen/fullscreen/fog/haze/proc/remove_mist()
	SIGNAL_HANDLER
	if(recipient)
		if(recipient.mob)
			UnregisterSignal(recipient.mob, COMSIG_MOB_LOGOUT)
		LAZYREMOVE(recipient.fog_limits, src)
		recipient.update_fog_hover(recipient.hovered_atom)
		for(var/anchor as anything in mist_images)
			recipient.images -= mist_images[anchor]
		for(var/turf/tile as anything in tile_images)
			recipient.images -= tile_images[tile]
	tile_images.Cut()
	weather = null
	mist_images.Cut()
	recipient = null

/atom/movable/screen/fullscreen/fog/haze/proc/limit_at(turf/tile)
	if(!weather || !tile || weather.ground_mist || !(tile.z in weather.impacted_z_levels))
		return INFINITY
	var/amount = weather.view_coverage(tile, eye_fog, xray_tiles) * density_scale
	if(amount <= 0)
		return INFINITY
	return weather.identification_limit / (amount * weather.bank_density(tile))

/atom/movable/screen/fullscreen/fog/haze/proc/fade_fraction()
	var/remaining = max(0, fade_until - world.time) / FOG_VIEW_FADE
	return inside_fog ? 1 - remaining : remaining

/atom/movable/screen/fullscreen/fog/haze/proc/update_tiles(list/affected, list/scene)
	var/fade_time = fade_until - world.time
	var/list/mask_tiles = fade_time > 0 && !inside_fog && scene ? scene : affected
	var/fraction = fade_fraction()
	for(var/turf/tile as anything in tile_images - mask_tiles)
		recipient.images -= tile_images[tile]
		tile_images -= tile
	for(var/turf/tile in mask_tiles)
		var/opacity = round(255 * affected[tile])
		var/image/mask_tile = tile_images[tile]
		if(!mask_tile)
			mask_tile = create_mask_tile(tile)
			if(fade_time > 0)
				mask_tile.alpha = round(inside_fog ? opacity * fraction : opacity + (255 - opacity) * fraction)
			tile_images[tile] = mask_tile
			recipient.images += mask_tile
		if(mask_tile.alpha == opacity)
			continue
		if(fade_time > 0)
			animate(mask_tile, alpha = opacity, time = fade_time)
		else if(eye_fog < 1 && weather.settled && mask_tile.alpha < opacity && !weather.drift_fade_steps[tile])
			animate(mask_tile, alpha = opacity, time = CREEPING_FOG_STEP, flags = ANIMATION_END_NOW)
		else
			mask_tile.alpha = opacity

/atom/movable/screen/fullscreen/fog/haze/proc/create_mask_tile(turf/tile)
	var/image/mask_tile = image('icons/effects/alphacolors.dmi', tile, "white")
	mask_tile.plane = FOG_MASK_PLANE
	mask_tile.appearance_flags = RESET_TRANSFORM | RESET_COLOR | RESET_ALPHA
	mask_tile.mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	return mask_tile

/atom/movable/screen/fullscreen/fog/haze/proc/update_mist(mob/viewer, strength, list/affected, list/scene, datum/weather/fog/event, list/clear_drift)
	if(recipient != viewer.client)
		remove_mist()
		recipient = viewer.client
		RegisterSignal(viewer, COMSIG_MOB_LOGOUT, PROC_REF(remove_mist))
	weather = event
	density_scale = strength
	var/turf/eye_turf = get_turf(recipient.eye)
	if(!floor_only)
		LAZYSET(recipient.fog_limits, src, limit_at(eye_turf))
		recipient.update_fog_hover(recipient.hovered_atom)
		update_tiles(affected, scene)
	if(world.time < next_detail_update && last_eye_turf == eye_turf)
		return
	last_eye_turf = eye_turf
	next_detail_update = world.time + 0.3 SECONDS
	var/list/visible = list()
	var/density = strength * weather.mist_strength
	if(floor_only)
		for(var/turf/tile as anything in affected)
			add_floor_mist(tile, density, affected[tile], visible)
	else if(eye_turf && density > 0)
		for(var/turf/tile as anything in clear_drift)
			add_floor_mist(tile, density, weather.drift[tile], visible)
		var/list/wakes = list()
		var/direct_view = !isobserver(viewer) && !isaicamera(recipient.eye) && !istype(recipient.eye, /obj/machinery/camera)
		var/thermal = direct_view && ((viewer.sight & SEE_MOBS) || HAS_TRAIT(viewer, TRAIT_THERMAL_VISION))
		for(var/mob/living/carrier in scene)
			if(carrier.invisibility > viewer.see_invisible || !carrier.alpha || !affected[carrier.loc])
				continue
			if(carrier.last_move_time && world.time - carrier.last_move_time < 1.5 SECONDS)
				for(var/y in carrier.y - 1 to carrier.y + 1)
					if(y % 3)
						continue
					var/x = carrier.x
					var/offset = (x + (y % 6)) % 4
					if(offset == 2)
						continue
					var/turf/wake = locate(x + (offset == 3 ? 1 : -offset), y, carrier.z)
					if(wake)
						wakes[wake] = TRUE
			if(thermal && carrier != viewer && carrier.stat != DEAD && get_dist_euclidean(eye_turf, carrier) >= limit_at(carrier.loc))
				add_heat_signature(carrier, density * affected[carrier.loc], visible)
			var/obj/item/flashlight/torch = carried_light(carrier)
			if(torch)
				add_halo(carrier, torch, eye_turf, density, affected, visible)
		for(var/turf/tile as anything in affected)
			if(weather.settled?[tile] && affected[tile] < 1 && !weather.drift_fade_steps[tile])
				add_floor_mist(tile, density * (1 - affected[tile]), weather.drift[tile], visible)
				continue
			if(affected[tile] < 1 && !weather.settled)
				add_floor_mist(tile, density, affected[tile], visible)
				continue
			if(tile.y % 3 || (tile.x + (tile.y % 6)) % 4)
				continue
			var/image/wisp = mist_images[tile]
			if(wisp && wisp.plane == GAME_PLANE)
				recipient.images -= wisp
				mist_images -= tile
				wisp = null
			if(!wisp)
				wisp = image('icons/effects/weather/fog/wisp.dmi', tile, "wisp", FULLSCREEN_LAYER - 0.1, pixel_x = -64, pixel_y = -64)
				wisp.appearance_flags |= RESET_TRANSFORM
				wisp.plane = FOG_SPRITE_PLANE
				wisp.mouse_opacity = MOUSE_OPACITY_TRANSPARENT
				wisp.color = weather.tint
				if(weather.ground_mist)
					wisp.transform = matrix().Scale(1, 0.42)
					wisp.pixel_y -= 10
				else
					wisp.transform = matrix().Turn(90 * ((tile.x + tile.y) % 4))
				recipient.images += wisp
			var/opacity = density * affected[tile] * weather.bank_density(tile)
			if(wakes[tile])
				opacity *= 0.22
			var/new_alpha = round(255 * opacity)
			if(!mist_images[tile])
				wisp.alpha = new_alpha
			else if(abs(wisp.alpha - new_alpha) >= 3)
				animate(wisp, alpha = new_alpha, time = 1 SECONDS)
			visible[tile] = wisp
			if(weather.glowing)
				add_glimmer(tile, weather.tint, opacity, visible)
		for(var/obj/source in scene)
			if(!source.light_on)
				continue
			if(istype(source, /obj/machinery/light) || (istype(source, /obj/item/flashlight) && isturf(source.loc)))
				add_halo(source, source, eye_turf, density, affected, visible)
	for(var/anchor as anything in mist_images - visible)
		recipient.images -= mist_images[anchor]
	mist_images = visible

/datum/weather/fog/proc/create_floor_mist(turf/tile)
	var/image/mist
	if(tile)
		mist = image('icons/effects/weather/fog/mist.dmi', tile, "fog", BELOW_OBJ_LAYER)
		mist.appearance_flags = RESET_COLOR | RESET_TRANSFORM | RESET_ALPHA
		mist.alpha = 0
	else
		mist = mutable_appearance('icons/effects/weather/fog/mist.dmi', "fog", BELOW_OBJ_LAYER)
	mist.plane = GAME_PLANE
	mist.mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	if(floor_mist_tint)
		var/static/icon/creeping_mist
		if(!creeping_mist)
			creeping_mist = icon('icons/effects/weather/fog/mist.dmi', "fog")
			creeping_mist.MapColors(0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,2, 1,1,1,0.46)
		mist.icon = creeping_mist
		mist.icon_state = ""
		mist.blend_mode = BLEND_OVERLAY
		mist.color = floor_mist_tint
	else
		mist.blend_mode = BLEND_ADD
		mist.color = tint
	return mist

/atom/movable/screen/fullscreen/fog/haze/proc/add_floor_mist(turf/tile, density, amount, list/visible)
	var/image/mist = mist_images[tile]
	if(mist && mist.plane != GAME_PLANE)
		recipient.images -= mist
		mist = null
	var/opacity = round(255 * density * sqrt(amount))
	if(!mist)
		mist = weather.create_floor_mist(tile)
		if(weather.settled)
			mist.alpha = opacity
		recipient.images += mist
	if(mist.alpha != opacity)
		animate(mist, alpha = opacity, time = weather.settled ? CREEPING_FOG_STEP : 0.9 SECONDS, flags = ANIMATION_END_NOW)
	visible[tile] = mist

/atom/movable/screen/fullscreen/fog/haze/proc/add_glimmer(turf/tile, tint, density, list/visible)
	var/key = "glow_[REF(tile)]"
	var/image/spark = mist_images[key]
	if(!spark)
		spark = image('icons/effects/weather/fog/halo.dmi', tile, "halo", FULLSCREEN_LAYER - 0.05, pixel_x = -32, pixel_y = -32)
		spark.appearance_flags |= RESET_TRANSFORM
		spark.plane = FOG_SPRITE_PLANE
		spark.mouse_opacity = MOUSE_OPACITY_TRANSPARENT
		spark.blend_mode = BLEND_ADD
		spark.color = tint
		spark.alpha = 0
		spark.transform = matrix().Scale(0.18)
		recipient.images += spark
	var/phase = world.time * 3 + tile.x * 47 + tile.y * 19
	animate(
		spark,
		alpha = round(density * (125 + 90 * sin(phase))),
		pixel_x = -32 + round(17 * cos(phase)),
		pixel_y = -32 + round(10 * sin(phase)),
		time = 1 SECONDS,
	)
	visible[key] = spark

/atom/movable/screen/fullscreen/fog/haze/proc/add_heat_signature(mob/living/target, density, list/visible)
	var/key = "heat_[REF(target)]"
	var/image/heat = mist_images[key]
	if(!heat)
		if(ishuman(target))
			heat = image('icons/mob/simple_human.dmi', target, "faceless")
		else
			heat = image(target.icon, target, target.icon_state)
		heat.plane = FOG_SPRITE_PLANE
		heat.layer = FULLSCREEN_LAYER + 0.3
		heat.mouse_opacity = MOUSE_OPACITY_TRANSPARENT
		heat.color = list(0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,1, 1,0.42,0.12,0)
		recipient.images += heat
	heat.alpha = round(175 * density)
	visible[key] = heat

/atom/movable/screen/fullscreen/fog/haze/proc/carried_light(mob/living/carrier)
	for(var/obj/item/flashlight/torch in carrier)
		if(torch.light_on && torch.light_range > 0 && torch.light_power > 0)
			return torch

/atom/movable/screen/fullscreen/fog/haze/proc/add_halo(atom/movable/anchor, atom/emitter, turf/eye_turf, density, list/affected, list/visible)
	if(!emitter.light_on || emitter.light_range <= 0 || emitter.light_power <= 0)
		return
	var/turf/origin = get_turf(anchor)
	if(!anchor.alpha || anchor.invisibility > recipient.mob.see_invisible || !affected[origin])
		return
	if(istype(anchor, /obj/machinery/light/floor) || istype(anchor, /obj/item/flashlight))
		for(var/atom/movable/cover as anything in anchor.loc)
			if(cover.plane != anchor.plane || !COMPARE_LAYERS(cover.layer, anchor.layer))
				continue
			if(!cover.alpha || cover.invisibility > recipient.mob.see_invisible)
				continue
			if(cover.density || istype(cover, /obj/structure) || istype(cover, /obj/machinery) || isitem(cover))
				return
	var/distance = get_dist_euclidean(eye_turf, anchor)
	density *= affected[origin] * (1 - weather.light_absorption)
	var/limit = limit_at(origin)
	if(distance >= limit + 2)
		return
	var/image/halo = mist_images[anchor]
	if(!halo)
		halo = image('icons/effects/weather/fog/halo.dmi', anchor, "halo", FULLSCREEN_LAYER + 0.2, pixel_x = -32, pixel_y = -32)
		halo.plane = FOG_SPRITE_PLANE
		halo.appearance_flags |= RESET_TRANSFORM
		halo.blend_mode = BLEND_ADD
		halo.mouse_opacity = MOUSE_OPACITY_TRANSPARENT
		if(istype(anchor, /obj/machinery/light))
			var/obj/machinery/light/fixture = anchor
			var/offset = 0
			switch(fixture.base_state)
				if("tube")
					offset = 14
					halo.transform = (fixture.dir & (NORTH | SOUTH)) ? matrix().Scale(1.35, 0.7) : matrix().Scale(0.7, 1.35)
				if("bulb")
					offset = 11
			switch(fixture.dir)
				if(NORTH)
					halo.pixel_y += offset
				if(SOUTH)
					halo.pixel_y -= offset
				if(EAST)
					halo.pixel_x += offset
				if(WEST)
					halo.pixel_x -= offset
		recipient.images += halo
	halo.color = emitter.light_color || COLOR_WHITE
	var/scattering = clamp(distance / 5, 0.1, 1) * clamp((limit + 2 - distance) / 2, 0, 1)
	halo.alpha = round(140 * density * scattering * min(1, emitter.light_power))
	visible[anchor] = halo
	if(istype(emitter, /obj/machinery/light) && emitter.light_color)
		var/list/channels = rgb2num(emitter.light_color)
		if(channels[1] > channels[2] * 1.5 && channels[1] > channels[3] * 1.5)
			var/key = "spill_[REF(anchor)]"
			var/image/spill = mist_images[key]
			if(!spill)
				spill = image('icons/effects/weather/fog/halo.dmi', anchor, "halo", FULLSCREEN_LAYER - 0.1, pixel_x = halo.pixel_x, pixel_y = halo.pixel_y)
				spill.plane = FOG_SPRITE_PLANE
				spill.blend_mode = BLEND_ADD
				spill.mouse_opacity = MOUSE_OPACITY_TRANSPARENT
				spill.transform = matrix().Scale(2)
				recipient.images += spill
			spill.color = emitter.light_color
			spill.alpha = round(100 * density * clamp((limit + 2 - distance) / 2, 0, 1))
			visible[key] = spill

#undef FOG_SPRITE_PLANE
#undef FOG_MASK_PLANE
