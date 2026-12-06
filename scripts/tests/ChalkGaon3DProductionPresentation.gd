extends SceneTree
## Headless structural QA for original 3D art, procedural audio and action poses.
## Not a substitute for a real visual/audio playtest on Android.
var failures: Array[String] = []
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var scene := load("res://scenes/3d/game_world_3d.tscn") as PackedScene
	if scene == null:
		push_error("3D production presentation scene missing")
		quit(1)
		return
	var game := scene.instantiate()
	root.add_child(game)
	await process_frame
	for pair in [["Service pitched roof", "terracotta"], ["Well timber upright", "wood"], ["Masonry well", "stone"], ["House back", "plaster"], ["LooseBrick", "brick"], ["Tree crown", "foliage"], ["Charpai woven platform", "fabric"]]:
		_check(game._surface_category(pair[0]) == pair[1], "Correct material category: " + pair[0])
		_check(game.material_textures.has(pair[1]), "Shared texture exists: " + pair[1])
	var art := game.get_node_or_null("AuthoredVillageDressing") as VillageArt3D
	_check(art != null, "Original modular village dressing loaded")
	if art != null:
		# Test actual design invariants rather than the old scattered-prop count.
		_check(art.get_child_count() >= 40, "Village has planned facade and landscape detail")
		for color_key in ["leaf", "leaf_light"]:
			var grass := art.get_node_or_null("PlantedVillageEdge_" + color_key) as MultiMeshInstance3D
			_check(grass != null and grass.multimesh != null and grass.multimesh.instance_count >= 80, "Edge vegetation is batched")
		# Dummy/headless renderer cannot read back GPU instance transforms.
		# Validate the actual authored array used to populate both batches.
		_check(art.planted_positions.size() >= 160, "Authored positions for both vegetation batches")
		for position in art.planted_positions:
			_check(absf(position.z) >= 22.5, "Grass remains outside public lanes and rooms")
		var wells := 0
		var charpais := 0
		for child in game.get_children():
			if child is StaticBody3D and child.name.begins_with("Masonry well"):
				wells += 1
				_check(child.is_in_group("graybox_surfaces"), "Well blocks searcher and accepts chalk")
				_check((child.get_child(0) as CollisionShape3D).shape is CylinderShape3D and (child.get_child(1) as MeshInstance3D).mesh is CylinderMesh, "Well visual and collision geometry match")
			if child is StaticBody3D and child.name.begins_with("Charpai woven platform"):
				charpais += 1
				_check(child.is_in_group("graybox_surfaces"), "Charpai surface is physical and chalk-receiving")
		_check(wells == 2 and charpais == 2, "Two actual wells and two actual charpais are integrated into compounds")
	var sound := game.get_node_or_null("SpatialVillageSoundscape") as VillageSoundscape3D
	_check(sound != null, "Spatial village soundscape loaded")
	if sound != null:
		var wind := sound._wave("wind", 1.0, true)
		var bird := sound._wave("bird", 0.5, false)
		var steps := sound._wave("step_earth", 0.2, false)
		_check(wind.data.size() == VillageSoundscape3D.RATE * 2, "Original wind PCM generated")
		_check(wind.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Ambient loop is seamless at stream level")
		_check(bird.data.size() > 1000 and steps.data.size() > 1000, "Bird and footstep samples generated")
		for kind in ["chalk", "strike", "cover_lift", "cover_drop", "coin_flip", "coin_clink", "warning", "argument"]:
			var duration := VillageSoundscape3D.cue_duration(kind)
			var clip := sound._wave(kind, duration, false)
			_check(clip.data.size() == int(VillageSoundscape3D.RATE * duration) * 2, "Complete cached cue: " + kind)
			_check(clip.data.decode_s16(0) == 0 and clip.data.decode_s16(clip.data.size() - 2) == 0, "Cue has click-free endpoints: " + kind)
		_check(wind.data.decode_s16(0) == wind.data.decode_s16(wind.data.size() - 2), "Loop seam has matched samples")
		_check(VillageSoundscape3D.stride_metres(8.0, false) > VillageSoundscape3D.stride_metres(2.0, false), "Running stride longer than slow walk")
		_check(VillageSoundscape3D.stride_metres(2.0, true) < VillageSoundscape3D.stride_metres(2.0, false), "Crouched stride shorter")
	var avatar := game.cpu_body.get_node_or_null("CpuAvatar") as CharacterRig3D
	_check(avatar != null, "CPU has animated articulated rig")
	if avatar != null:
		avatar.set_pose("inspect", 1.0)
		avatar._process(0.2)
		_check(avatar.right_arm.rotation.x < -0.1, "Search inspection pose animates arm")
		avatar.set_pose("strike", 1.0)
		avatar._process(0.2)
		_check(avatar.pose == "strike", "Strike pose available")
	_check(game.phase_progress is ProgressBar, "Polished clock progress bar exists")
	_check(game.aiming_reticle is Label, "Drawing/search reticle exists")
	_check(game.interaction_hint is Label, "Context-sensitive action prompt exists")
	_check(game.performance_qa is AndroidPerformance3D, "Opt-in Android QA sampler attached")
	_check(game.pause_menu is PanelContainer, "Accessible pause and audio settings overlay exists")
	game._set_match_paused(true)
	_check(game.match_paused and game.pause_menu.visible, "Pause shows usable settings overlay")
	_check(sound != null and sound.paused, "Pause suspends 3D soundscape")
	game._set_match_paused(false)
	_check(not game.match_paused and not game.pause_menu.visible, "Resume hides settings and returns control")
	_check(sound != null and not sound.paused, "Resume restores 3D soundscape")
	# Discoverability: the on-screen hint must name the verb that works in this phase.
	game.phase = "RESULT"
	game._update_hud()
	_check(game.interaction_hint.text.contains("R: PLAY AGAIN"), "RESULT hint offers replay")
	_check(not game.interaction_hint.text.contains("DRAW"), "RESULT hint never offers drawing")
	_check(not game.action_panel.visible and not game.phase_hud.visible and not game.aiming_reticle.visible, "Result hides gameplay HUD")
	game.phase = "DRAWING"
	game.drawing_mode = false
	game._update_hud()
	_check(game.interaction_hint.text.contains("F: CHALK MODE"), "DRAWING hint offers chalk mode")
	_check(game.action_panel.visible, "New phase reveals brief context")
	game._update_hud(game.HUD_CONTEXT_SECONDS + 0.1)
	_check(not game.action_panel.visible and not game.info.visible, "Ordinary instructions expire without duplicate message")
	game.drawing_mode = true
	game._update_hud()
	_check(game.interaction_hint.text.contains("LEFT DRAG"), "Chalk mode hint explains left-drag drawing")
	game.drawing_mode = false
	game.phase = "MEETING"
	game._update_hud()
	_check(game.interaction_hint.text.contains("HEADS") and game.interaction_hint.text.contains("TAILS"), "MEETING hint names the coin call")
	# Actual phase transition, seeded authoritative result and visual
	# coin clock must not reveal winner before the physical landing.
	for face in [0,1]:
		game.phase="MEETING"
		game.coin_call=face
		game._advance_phase()
		_check(game.phase=="COIN_RESULT" and not game.coin_landed,"Coin starts unrevealed")
		game.phase_left=game.coin_result_seconds*.55
		game._update_physical_coin()
		game._update_hud()
		_check(not game.coin_landed and game.coin_face_label.text=="TOSS..." and not game.interaction_hint.text.contains("Toss:") and game.message!=game.coin_summary,"No result leakage during actual toss")
		game.phase_left=game.coin_result_seconds*.34
		game._update_physical_coin()
		game._update_hud()
		_check(game.coin_landed and game.interaction_hint.text==game.coin_summary and game.coin_face_label.text.begins_with("HEADS" if game.coin_face==0 else "TAILS"),"Result revealed only after landing")
	game.coin_panel.hide()
	game.physical_coin.hide()
	game.phase_banner_seconds=0.0
	game.phase = "SEARCHING"
	game.searcher = game.HUMAN_ID
	game._update_hud()
	_check(game.interaction_hint.text.contains("E: STRIKE"), "Searcher hint names the strike key")
	game.searcher = game.CPU_ID
	game._update_hud()
	_check(not game.interaction_hint.text.contains("STRIKE"), "Defender hint hides the inert strike key")
	# A refused draw must say which of the three rules stopped it.
	var chalk_surface: CollisionObject3D
	for child in game.get_children():
		if child is StaticBody3D and child.name.begins_with("Masonry well"):
			chalk_surface = child
			break
	_check(chalk_surface != null, "Chalk-receiving surface available for rejection checks")
	if chalk_surface != null:
		var off_surface := DrawController3D.reject_reason({}, game.HUMAN_ID, Vector3.ZERO, 9.0)
		var wrong_side := DrawController3D.reject_reason({"collider": chalk_surface, "position": Vector3(27, 0.5, 0)}, game.HUMAN_ID, Vector3(-27, 1.3, 0), 9.0)
		var too_far := DrawController3D.reject_reason({"collider": chalk_surface, "position": Vector3(-50, 0.5, 0)}, game.HUMAN_ID, Vector3(-27, 1.3, 0), 9.0)
		_check(off_surface == DrawController3D.REJECT_OFF_SURFACE, "Off-surface press explains itself")
		_check(wrong_side == DrawController3D.REJECT_WRONG_SIDE, "Opponent-half press explains itself")
		_check(too_far == DrawController3D.REJECT_TOO_FAR, "Out-of-reach press explains itself")
		var reasons: Array[String] = []
		game.draw_controller.draw_rejected.connect(func(reason: String) -> void: reasons.append(reason))
		game.draw_controller.draw_range = 0.001
		game.draw_controller._begin_stroke(Vector2(640, 360))
		_check(reasons.size() == 1 and not reasons[0].is_empty(), "Refused press reports why")
		game._update_hud()
		_check(reasons.size() == 1 and game.interaction_hint.text == reasons[0] and game.action_panel.visible, "HUD shows the rejection instead of a generic hint")
		game.hint_feedback_left = 0.0
		game._update_hud(game.HUD_CONTEXT_SECONDS + 0.1)
		_check(not game.action_panel.visible, "Rejected action notification expires")
	# Explicit structural test of the actual touch controls, while the
	# normal headless scene keeps desktop hints and no mobile overlay.
	game._make_touch_controls(true)
	game.phase="DRAWING"
	game._update_mobile_buttons()
	_check(game.mobile_buttons.has("PAUSE") and game.mobile_buttons.has("JUMP") and game.mobile_buttons.has("CROUCH"),"All movement controls registered for lifecycle")
	_check(game.mobile_buttons["JUMP"].visible and game.mobile_buttons["CROUCH"].visible,"Drawing has usable movement controls")
	game.phase="COIN_RESULT"
	game._update_mobile_buttons()
	_check(not game.mobile_buttons["JUMP"].visible and game.mobile_buttons["JUMP"].disabled and not game.mobile_buttons["CROUCH"].visible,"Coin toss freezes movement buttons")
	game.phase="RESULT"
	game._update_mobile_buttons()
	for caption in ["PAUSE","JUMP","CROUCH","DRAW","FIND","ARGUE","HEADS","TAILS"]:
		_check(not game.mobile_buttons[caption].visible and game.mobile_buttons[caption].disabled,"Result hides and disables "+caption)
	game.phase="DRAWING"
	game.camera_rig.view_valid=false
	game._request_interact()
	_check(not game.find_interact_requested,"Invalid camera cannot request a physical action")
	if failures.is_empty():
		print("CHALK_GAON_3D_PRODUCTION_PRESENTATION: PASS (structure/audio synthesis/poses/UI)")
		quit(0)
	else:
		for issue in failures:
			push_error("3D_PRODUCTION_PRESENTATION: " + issue)
		quit(1)
func _check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
