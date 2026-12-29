#define DEFAULT_MAP_SIZE 15

/datum/computer_file/program/secureye
	filename = "secureye"
	filedesc = "SecurEye"
	category = PROGRAM_CATEGORY_MISC
	program_icon_state = "camera"
	extended_desc = "This program allows access to standard security camera networks."
	requires_ntnet = TRUE
	transfer_access = list(ACCESS_SECURITY)
	size = 8
	tgui_id = "NtosSecurEye"
	program_icon = "eye"
	hardware_requirement = MC_CAMERA // Doesn't make sense to use a camera a lot, but this will get security off their ass
	power_consumption = 200 WATT

	var/list/network = list(CAMERA_NETWORK_STATION)
	/// Weakref to the active camera
	var/datum/weakref/camera_ref
	var/list/concurrent_users = list()

	// Stuff needed to render the map
	var/atom/movable/screen/map_view/camera/cam_screen

/datum/computer_file/program/secureye/New()
	. = ..()
	// Map name has to start and end with an A-Z character,
	// and definitely NOT with a square bracket or even a number.
	var/map_name = "camera_console_[REF(src)]_map"
	// Convert networks to lowercase
	for(var/i in network)
		network -= i
		network += LOWER_TEXT(i)
	// Initialize map objects
	cam_screen = new
	cam_screen.generate_view(map_name)

/datum/computer_file/program/secureye/Destroy()
	QDEL_NULL(cam_screen)
	return ..()

/datum/computer_file/program/secureye/on_ui_create(mob/user, datum/tgui/ui)
	// Update the camera, showing static if necessary and updating data if the location has moved.
	cam_screen.update_camera_feed(camera_ref?.resolve())

	var/user_ref = REF(user)
	// Ghosts shouldn't count towards concurrent users, which produces
	// an audible terminal_on click.
	if(isliving(user))
		concurrent_users += user_ref
	// Register map objects
	cam_screen.display_to(user, ui.window)

/datum/computer_file/program/secureye/ui_data()
	var/list/data = list()
	data["activeCamera"] = null
	var/obj/machinery/camera/active_camera = camera_ref?.resolve()
	cam_screen.update_camera_feed(active_camera)
	if(active_camera)
		data["activeCamera"] = list(
			name = active_camera.c_tag,
			ref = REF(active_camera),
			status = active_camera.status,
		)
	return data

/datum/computer_file/program/secureye/ui_static_data()
	var/list/data = list()
	data["network"] = network
	data["mapRef"] = cam_screen.assigned_map
	var/list/cameras = get_available_cameras()
	data["cameras"] = list()
	for(var/i in cameras)
		var/obj/machinery/camera/C = cameras[i]
		data["cameras"] += list(list(
			name = C.c_tag,
			ref = REF(C),
		))

	return data

/datum/computer_file/program/secureye/ui_act(action, params)
	. = ..()
	if(.)
		return
	switch(action)
		if("switch_camera")
			var/obj/machinery/camera/selected_camera = locate(params["camera"]) in GLOB.cameranet.cameras
			if(selected_camera)
				camera_ref = WEAKREF(selected_camera)
			else
				camera_ref = null
			ui_update()
			playsound(src, /datum/sound_effect/terminal_type, 5, FALSE)

			if(isnull(camera_ref))
				return TRUE

			cam_screen.update_camera_feed(camera_ref?.resolve())

			return TRUE

/datum/computer_file/program/secureye/on_ui_close(mob/user, datum/tgui/tgui)
	on_exit(user)

/datum/computer_file/program/secureye/kill_program(forced)
	. = ..()
	on_exit()

/datum/computer_file/program/secureye/proc/on_exit(mob/user)
	if(!ismob(user))
		user = usr
	if(!ismob(user))
		return
	var/user_ref = REF(user)
	var/is_living = isliving(user)
	// Living creature or not, we remove you anyway.
	concurrent_users -= user_ref
	// Unregister map objects
	cam_screen.hide_from(user)
	// Turn off the console
	if(length(concurrent_users) == 0 && is_living)
		camera_ref = null
		playsound(computer, 'sound/machines/terminal/terminal_off.ogg', 25, FALSE)

// Returns the list of cameras accessible from this computer
/datum/computer_file/program/secureye/proc/get_available_cameras()
	var/list/camlist = list()
	for(var/obj/machinery/camera/cam as anything in GLOB.cameranet.cameras)
		if(!is_station_level(cam.z))//Only show station cameras.
			continue
		if(!islist(cam.network))
			stack_trace("Camera in a cameranet has invalid camera network")
			continue
		if(!length(cam.network & network))
			continue
		camlist["[cam.c_tag]"] = cam
	return camlist

#undef DEFAULT_MAP_SIZE
