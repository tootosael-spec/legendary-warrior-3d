extends Node3D

# نموذج أولي مستقل: جميع المجسمات تُنشأ داخل Godot دون أصول خارجية.
var player: CharacterBody3D
var enemies: Array[CharacterBody3D] = []
var camera_pivot: Node3D
var attack_cooldown := 0.0
var message_label: Label
var health_label: Label
var stamina_label: Label
var stamina_bar: ProgressBar
var stamina_fill_style: StyleBoxFlat
var move_axis := 0.0
var forward_touch := 0.0
var jump_requested := false
var attack_requested := false
var health := 100
var captured := false
var boss_spawned := false
var boss_defeated := false
var second_flag_mesh: MeshInstance3D
var flag_mesh: MeshInstance3D
var sword_mesh: MeshInstance3D
var sword_hilt: MeshInstance3D
var sword_flash: MeshInstance3D
var camera_node: Camera3D
var camera_shake_time := 0.0
var camera_shake_power := 0.0
var left_leg_pivot: Node3D
var right_leg_pivot: Node3D
var left_arm_pivot: Node3D
var right_arm_pivot: Node3D
var player_body_mesh: MeshInstance3D
var walk_time := 0.0
var shield_pivot: Node3D
var shield_button_down := false
var is_blocking := false
var stamina := 100.0
var stamina_regen_delay := 0.0
var block_exhausted := false
var sword_audio: AudioStreamPlayer
var shield_audio: AudioStreamPlayer
var music_audio: AudioStreamPlayer
var joystick_control: Control
var joystick_knob: Panel
var joystick_touch_index := -1
var camera_touch_index := -1
var run_button_down := false

const SPEED := 6.0
const RUN_SPEED := 9.0
const JUMP_VELOCITY := 7.5
const GRAVITY := 20.0

func _ready() -> void:
	_build_world()
	_build_player()
	_build_enemies()
	_build_camera()
	_build_hud()
	_build_audio()
	_start_battle_music()

func _process(delta: float) -> void:
	attack_cooldown = maxf(0.0, attack_cooldown - delta)
	var wants_block := shield_button_down or Input.is_key_pressed(KEY_K)
	if not wants_block:
		block_exhausted = false
	is_blocking = wants_block and stamina > 0.0 and not block_exhausted
	if is_blocking:
		stamina = maxf(0.0, stamina - 12.0 * delta)
		stamina_regen_delay = 0.6
		if stamina <= 0.0:
			block_exhausted = true
			is_blocking = false
	else:
		stamina_regen_delay = maxf(0.0, stamina_regen_delay - delta)
		if not wants_block and stamina_regen_delay <= 0.0:
			stamina = minf(100.0, stamina + 22.0 * delta)
	if is_instance_valid(camera_node):
		if camera_shake_time > 0.0:
			camera_shake_time = maxf(0.0, camera_shake_time - delta)
			camera_node.position = Vector3(0, 4.5, 9.5) + Vector3(randf_range(-camera_shake_power, camera_shake_power), randf_range(-camera_shake_power, camera_shake_power), 0)
		else:
			camera_node.position = Vector3(0, 4.5, 9.5)
	if Input.is_action_just_pressed("ui_accept"):
		jump_requested = true
	if Input.is_key_pressed(KEY_J) or attack_requested:
		_try_attack()
		attack_requested = false
	if not captured and _all_enemies_defeated() and player.global_position.distance_to(Vector3(0, 0, -13)) < 4.0:
		captured = true
		flag_mesh.material_override = _mat(Color(0.95, 0.72, 0.12))
		_set_message("🏰 سيطرت على القلعة الأولى! ظهر زعيم القلعة الثانية.")
		_build_boss()
	elif captured and boss_spawned and not boss_defeated and _all_enemies_defeated() and player.global_position.distance_to(Vector3(0, 0, -48)) < 4.0:
		boss_defeated = true
		second_flag_mesh.material_override = _mat(Color(0.95, 0.72, 0.12))
		_set_message("👑 انتصار عظيم! سيطرت على القلعتين وهزمت الزعيم.")
	_update_hud()

func _physics_process(delta: float) -> void:
	if player == null:
		return
	if health <= 0:
		player.velocity = Vector3.ZERO
		return
	var axis := move_axis
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		axis -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		axis += 1.0
	axis = clampf(axis, -1.0, 1.0)
	var forward := -camera_pivot.global_basis.z
	forward.y = 0
	forward = forward.normalized()
	var right := camera_pivot.global_basis.x
	right.y = 0
	right = right.normalized()
	var direction := (right * axis + forward * clampf(_forward_axis() + forward_touch, -1.0, 1.0)).normalized()
	var current_speed := RUN_SPEED if run_button_down else SPEED
	player.velocity.x = direction.x * current_speed
	player.velocity.z = direction.z * current_speed
	if direction.length() > 0.1:
		player.rotation.y = atan2(-direction.x, -direction.z)
	if not player.is_on_floor():
		player.velocity.y -= GRAVITY * delta
	elif jump_requested:
		player.velocity.y = JUMP_VELOCITY
	jump_requested = false
	player.move_and_slide()
	_animate_player(delta)
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy.get_meta("alive", true):
			_enemy_turn(enemy, delta)
	camera_pivot.global_position = camera_pivot.global_position.lerp(player.global_position + Vector3(0, 1.6, 0), 5.0 * delta)

func _unhandled_input(event: InputEvent) -> void:
	# سحب الإصبع في النصف العلوي الأيمن يدوّر الكاميرا دون التأثير على أزرار القتال.
	var viewport_size := get_viewport().get_visible_rect().size
	if event is InputEventScreenTouch:
		if event.pressed:
			if event.position.x > viewport_size.x * 0.45 and event.position.y < viewport_size.y * 0.72:
				camera_touch_index = event.index
		elif event.index == camera_touch_index:
			camera_touch_index = -1
	elif event is InputEventScreenDrag and event.index == camera_touch_index:
		camera_pivot.rotation.y -= event.relative.x * 0.006
		camera_node.rotation.x = clampf(camera_node.rotation.x - event.relative.y * 0.004, -1.05, -0.12)

func _on_joystick_gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and joystick_touch_index == -1:
			joystick_touch_index = event.index
			_update_joystick(event.position)
		elif not event.pressed and event.index == joystick_touch_index:
			joystick_touch_index = -1
			_reset_joystick()
	elif event is InputEventScreenDrag and event.index == joystick_touch_index:
		_update_joystick(event.position)

func _update_joystick(pointer_position: Vector2) -> void:
	if not is_instance_valid(joystick_control) or not is_instance_valid(joystick_knob):
		return
	var center := joystick_control.size * 0.5
	var offset := pointer_position - center
	if offset.length() > 54.0:
		offset = offset.normalized() * 54.0
	move_axis = clampf(offset.x / 54.0, -1.0, 1.0)
	forward_touch = clampf(-offset.y / 54.0, -1.0, 1.0)
	joystick_knob.position = center + offset - joystick_knob.size * 0.5

func _reset_joystick() -> void:
	move_axis = 0.0
	forward_touch = 0.0
	if is_instance_valid(joystick_knob) and is_instance_valid(joystick_control):
		joystick_knob.position = (joystick_control.size - joystick_knob.size) * 0.5

func _forward_axis() -> float:
	var v := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		v += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		v -= 1.0
	return v

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.38, 0.52, 0.66)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.65, 0.72, 0.82)
	environment.ambient_light_energy = 0.68
	# تدرج لوني سينمائي وضباب جوي خفيف لزيادة عمق ساحة المعركة.
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.58, 0.63, 0.66)
	environment.fog_density = 0.004
	environment.fog_sky_affect = 0.25
	env.environment = environment
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -30, 0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 75.0
	sun.light_angular_distance = 0.45
	add_child(sun)
	_box("أرض ساحة القلعتين", Vector3(0, -0.55, -20), Vector3(42, 1, 82), Color(0.32, 0.38, 0.27))
	var ground_body := StaticBody3D.new()
	ground_body.name = "تصادم أرضية الساحة"
	add_child(ground_body)
	var ground_collision := CollisionShape3D.new()
	var ground_shape := BoxShape3D.new()
	ground_shape.size = Vector3(42, 1, 82)
	ground_collision.shape = ground_shape
	ground_collision.position = Vector3(0, -0.55, -20)
	ground_body.add_child(ground_collision)
	# الجدران والأبراج والبوابة
	_box("السور الخلفي", Vector3(0, 3, -18), Vector3(30, 6, 1.2), Color(0.48, 0.47, 0.43))
	_box("السور الأيسر", Vector3(-15, 3, -5), Vector3(1.2, 6, 26), Color(0.48, 0.47, 0.43))
	_box("السور الأيمن", Vector3(15, 3, -5), Vector3(1.2, 6, 26), Color(0.48, 0.47, 0.43))
	for x in [-14.0, -7.0, 0.0, 7.0, 14.0]:
		_box("شرفة السور", Vector3(x, 6.25, -18), Vector3(2.0, 0.6, 1.8), Color(0.35, 0.34, 0.32))
	for p in [Vector3(-14, 3.5, -18), Vector3(14, 3.5, -18), Vector3(-15, 3.5, 7), Vector3(15, 3.5, 7)]:
		_tower(p)
	_box("بوابة القلعة", Vector3(0, 2.2, -17.2), Vector3(5, 4.4, 0.8), Color(0.22, 0.16, 0.12))
	_box("طريق حجري", Vector3(0, -0.02, -7), Vector3(5, 0.12, 24), Color(0.48, 0.46, 0.4))
	# راية السيطرة
	flag_mesh = _box("راية القلعة", Vector3(0, 4.4, -13), Vector3(0.16, 3.2, 0.16), Color(0.24, 0.2, 0.16))
	var banner := _box("قماش الراية", Vector3(0.85, 5.3, -13), Vector3(1.7, 1.0, 0.12), Color(0.55, 0.12, 0.1))
	flag_mesh = banner
	# القلعة الثانية ومنطقة مواجهة الزعيم
	_box("سور القلعة الثانية الخلفي", Vector3(0, 3, -56), Vector3(26, 6, 1.2), Color(0.36, 0.39, 0.46))
	_box("سور القلعة الثانية الأيسر", Vector3(-13, 3, -43), Vector3(1.2, 6, 26), Color(0.36, 0.39, 0.46))
	_box("سور القلعة الثانية الأيمن", Vector3(13, 3, -43), Vector3(1.2, 6, 26), Color(0.36, 0.39, 0.46))
	_tower(Vector3(-12, 3.5, -55))
	_tower(Vector3(12, 3.5, -55))
	_box("بوابة القلعة الثانية", Vector3(0, 2.2, -55.2), Vector3(5, 4.4, 0.8), Color(0.18, 0.16, 0.22))
	second_flag_mesh = _box("راية القلعة الثانية", Vector3(0, 4.4, -48), Vector3(0.16, 3.2, 0.16), Color(0.24, 0.2, 0.16))
	var second_banner := _box("راية الزعيم", Vector3(0.85, 5.3, -48), Vector3(1.7, 1.0, 0.12), Color(0.25, 0.16, 0.55))
	second_flag_mesh = second_banner
	_build_battlefield_environment()
	_set_message("اهزم الحراس الثلاثة ثم اقترب من راية القلعة الأولى")

func _build_battlefield_environment() -> void:
	# تحصينات حجرية مسننة تضيف عمقاً بصرياً إلى أسوار القلعتين.
	for z in [-18.0, -56.0]:
		var wall_width := 30.0 if z == -18.0 else 26.0
		var half_width := wall_width * 0.5
		var step := 2.2
		var x := -half_width + 1.0
		while x < half_width - 0.5:
			_box("شرفة حجرية مسننة", Vector3(x, 6.55, z), Vector3(0.9, 0.9, 1.35), Color(0.43, 0.43, 0.41))
			x += step
	# كتل حجرية بارزة وتفاصيل عند قواعد الأبراج.
	for z in [-18.0, -56.0]:
		for x in [-10.0, -5.0, 5.0, 10.0]:
			_box("دعامة سور حجرية", Vector3(x, 2.8, z + 0.72), Vector3(1.1, 5.5, 0.45), Color(0.39, 0.39, 0.37))
	# طريق حجري متدرج بين القلعتين.
	for z in [-20.0, -24.0, -28.0, -32.0, -36.0, -40.0, -44.0, -48.0]:
		for x in [-1.8, 0.0, 1.8]:
			var slab := _mesh_box(Vector3(x, 0.035, z), Vector3(1.65, 0.12, 2.8), Color(0.43, 0.42, 0.39))
			slab.rotation.y = randf_range(-0.035, 0.035)
			add_child(slab)
	# تلال بعيدة تكسر الأفق المسطح وتؤطر ساحة القتال.
	for hill in [
		[Vector3(-29, -1.5, -12), Vector3(18, 8, 24)],
		[Vector3(30, -1.8, -28), Vector3(22, 10, 30)],
		[Vector3(-27, -1.8, -48), Vector3(20, 11, 26)],
		[Vector3(28, -1.5, -58), Vector3(22, 9, 28)]
	]:
		var mound := _mesh_sphere(hill[0], 1.0, Color(0.24, 0.30, 0.23))
		mound.scale = hill[1]
		add_child(mound)
	# أشجار متناثرة على أطراف الميدان بعيداً عن مسار المحارب.
	for p in [
		Vector3(-18, 0, 2), Vector3(19, 0, -3), Vector3(-20, 0, -12),
		Vector3(20, 0, -17), Vector3(-19, 0, -27), Vector3(19, 0, -31),
		Vector3(-20, 0, -42), Vector3(20, 0, -46), Vector3(-18, 0, -57),
		Vector3(19, 0, -60)
	]:
		_add_battle_tree(p)
	# صخور وأنقاض حول الطريق وأطراف الأسوار.
	for p in [
		Vector3(-8, 0, -4), Vector3(9, 0, -9), Vector3(-11, 0, -16),
		Vector3(10, 0, -21), Vector3(-9, 0, -26), Vector3(11, 0, -33),
		Vector3(-10, 0, -39), Vector3(9, 0, -45), Vector3(-8, 0, -51),
		Vector3(10, 0, -58), Vector3(-16, 0, -7), Vector3(16, 0, -37)
	]:
		_add_battle_rock(p)
	# مشاعل عند مداخل القلاع لإضاءة البوابات.
	_add_battle_torch(Vector3(-3.8, 0, -16.4))
	_add_battle_torch(Vector3(3.8, 0, -16.4))
	_add_battle_torch(Vector3(-3.8, 0, -54.4))
	_add_battle_torch(Vector3(3.8, 0, -54.4))

func _add_battle_tree(pos: Vector3) -> void:
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.22
	trunk.bottom_radius = 0.38
	trunk.height = 3.2
	var trunk_mesh := MeshInstance3D.new()
	trunk_mesh.mesh = trunk
	trunk_mesh.position = pos + Vector3(0, 1.6, 0)
	trunk_mesh.material_override = _mat(Color(0.25, 0.16, 0.09))
	add_child(trunk_mesh)
	for canopy in [Vector3(0, 3.5, 0), Vector3(-0.65, 3.0, 0.1), Vector3(0.6, 3.0, -0.1)]:
		var leaves := _mesh_sphere(pos + canopy, 1.15, Color(0.16, 0.28, 0.16))
		leaves.scale = Vector3(1.0, 1.25, 1.0)
		add_child(leaves)

func _add_battle_rock(pos: Vector3) -> void:
	var rock := _mesh_sphere(pos + Vector3(0, 0.45, 0), 1.0, Color(0.31, 0.31, 0.29))
	rock.scale = Vector3(randf_range(0.55, 1.25), randf_range(0.35, 0.8), randf_range(0.55, 1.1))
	rock.rotation.y = randf_range(0.0, TAU)
	add_child(rock)

func _add_battle_torch(pos: Vector3) -> void:
	var post := CylinderMesh.new()
	post.top_radius = 0.09
	post.bottom_radius = 0.14
	post.height = 2.0
	var post_mesh := MeshInstance3D.new()
	post_mesh.mesh = post
	post_mesh.position = pos + Vector3(0, 1.0, 0)
	post_mesh.material_override = _mat(Color(0.20, 0.13, 0.08))
	add_child(post_mesh)
	var flame := _mesh_sphere(pos + Vector3(0, 2.15, 0), 0.22, Color(1.0, 0.48, 0.12))
	var flame_material := _mat(Color(1.0, 0.35, 0.06))
	flame_material.emission_enabled = true
	flame_material.emission = Color(1.0, 0.22, 0.03)
	flame_material.emission_energy_multiplier = 2.0
	flame.material_override = flame_material
	add_child(flame)

func _tower(pos: Vector3) -> void:
	_box("برج حجري", pos, Vector3(3.6, 8, 3.6), Color(0.42, 0.42, 0.4))
	_box("قمة البرج", pos + Vector3(0, 4.2, 0), Vector3(4.2, 0.6, 4.2), Color(0.28, 0.3, 0.31))

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "المحارب"
	add_child(player)
	# جذع مدرع بانحناءة بشرية بدلاً من كتلة مكعبة.
	var torso_shape := CapsuleMesh.new()
	torso_shape.radius = 0.37
	torso_shape.height = 1.35
	torso_shape.radial_segments = 12
	player_body_mesh = MeshInstance3D.new()
	player_body_mesh.mesh = torso_shape
	player_body_mesh.position = Vector3(0, 1.18, 0)
	player_body_mesh.material_override = _mat(Color(0.12, 0.24, 0.34))
	player.add_child(player_body_mesh)
	var head := _mesh_sphere(Vector3(0, 2.02, 0), 0.31, Color(0.72, 0.49, 0.34))
	head.scale = Vector3(0.92, 1.08, 0.9)
	player.add_child(head)
	player.add_child(_mesh_box(Vector3(0, 1.72, 0), Vector3(0.22, 0.28, 0.22), Color(0.65, 0.43, 0.30)))
	# خوذة معدنية بقبة وحافة أمامية وواقي خدّين.
	var helmet_dome := _mesh_sphere(Vector3(0, 2.27, 0.02), 0.34, Color(0.58, 0.49, 0.31))
	helmet_dome.scale = Vector3(1.12, 0.78, 1.0)
	player.add_child(helmet_dome)
	player.add_child(_mesh_box(Vector3(0, 2.13, -0.25), Vector3(0.62, 0.10, 0.22), Color(0.72, 0.59, 0.34)))
	player.add_child(_mesh_box(Vector3(-0.27, 1.94, 0.02), Vector3(0.12, 0.38, 0.2), Color(0.55, 0.46, 0.31)))
	player.add_child(_mesh_box(Vector3(0.27, 1.94, 0.02), Vector3(0.12, 0.38, 0.2), Color(0.55, 0.46, 0.31)))
	# صفائح صدر وخصر متدرجة تعطي الدرع طبقات واضحة.
	player.add_child(_mesh_box(Vector3(0, 1.42, -0.285), Vector3(0.54, 0.42, 0.10), Color(0.68, 0.52, 0.25)))
	player.add_child(_mesh_box(Vector3(0, 1.08, -0.31), Vector3(0.58, 0.16, 0.12), Color(0.48, 0.37, 0.22)))
	player.add_child(_mesh_box(Vector3(0, 0.91, -0.22), Vector3(0.72, 0.28, 0.12), Color(0.16, 0.22, 0.29)))
	# واقيات كتف معدنية فوق الذراعين.
	var left_pauldron := _mesh_sphere(Vector3(-0.49, 1.73, 0), 0.29, Color(0.58, 0.51, 0.36))
	left_pauldron.scale = Vector3(1.2, 0.72, 1.0)
	player.add_child(left_pauldron)
	var right_pauldron := _mesh_sphere(Vector3(0.49, 1.73, 0), 0.29, Color(0.58, 0.51, 0.36))
	right_pauldron.scale = Vector3(1.2, 0.72, 1.0)
	player.add_child(right_pauldron)
	left_arm_pivot = _make_limb_pivot(Vector3(-0.48, 1.55, 0), Vector3(0.22, 0.9, 0.28), Color(0.12, 0.27, 0.43))
	player.add_child(left_arm_pivot)
	shield_pivot = Node3D.new()
	shield_pivot.position = Vector3(-0.58, 1.25, -0.32)
	var shield_plate := _mesh_box(Vector3(0, 0, 0), Vector3(0.78, 1.0, 0.18), Color(0.18, 0.36, 0.55))
	shield_pivot.add_child(shield_plate)
	var shield_emblem := _mesh_box(Vector3(0, 0, -0.105), Vector3(0.28, 0.48, 0.035), Color(0.88, 0.68, 0.2))
	shield_pivot.add_child(shield_emblem)
	player.add_child(shield_pivot)
	right_arm_pivot = _make_limb_pivot(Vector3(0.48, 1.55, 0), Vector3(0.22, 0.9, 0.28), Color(0.12, 0.27, 0.43))
	player.add_child(right_arm_pivot)
	left_leg_pivot = _make_limb_pivot(Vector3(-0.2, 0.7, 0), Vector3(0.24, 0.7, 0.3), Color(0.22, 0.24, 0.28))
	player.add_child(left_leg_pivot)
	right_leg_pivot = _make_limb_pivot(Vector3(0.2, 0.7, 0), Vector3(0.24, 0.7, 0.3), Color(0.22, 0.24, 0.28))
	player.add_child(right_leg_pivot)
	sword_mesh = _mesh_box(Vector3(0.62, 1.25, -0.1), Vector3(0.12, 1.25, 0.12), Color(0.78, 0.83, 0.88))
	player.add_child(sword_mesh)
	sword_hilt = _mesh_box(Vector3(0.62, 0.72, -0.1), Vector3(0.42, 0.13, 0.18), Color(0.35, 0.18, 0.08))
	player.add_child(sword_hilt)
	sword_flash = _mesh_sphere(Vector3(0.62, 1.25, -0.1), 0.34, Color(0.7, 0.9, 1.0))
	var flash_material := _mat(Color(0.55, 0.85, 1.0))
	flash_material.emission_enabled = true
	flash_material.emission = Color(0.35, 0.8, 1.0)
	flash_material.emission_energy_multiplier = 3.0
	sword_flash.material_override = flash_material
	sword_flash.scale = Vector3.ZERO
	player.add_child(sword_flash)
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = 2.2
	collider.shape = capsule
	collider.position.y = 1.1
	player.add_child(collider)
	player.position = Vector3(0, 0, 8)

func _build_boss() -> void:
	if boss_spawned:
		return
	boss_spawned = true
	var boss := CharacterBody3D.new()
	boss.name = "زعيم القلعة الثانية"
	add_child(boss)
	boss.position = Vector3(0, 0, -39)
	boss.scale = Vector3(1.65, 1.65, 1.65)
	boss.set_meta("alive", true)
	boss.set_meta("hp", 6)
	boss.set_meta("attack_timer", 0.0)
	boss.set_meta("boss", true)
	_build_enemy_armor(boss, Color(0.20, 0.13, 0.29), true)
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.48
	capsule.height = 2.2
	collider.shape = capsule
	collider.position.y = 1.1
	boss.add_child(collider)
	enemies.append(boss)
	_set_message("⚔ ظهر زعيم القلعة! يحتاج إلى ست ضربات لإسقاطه.")

func _build_enemies() -> void:
	for index in range(3):
		var z := [0.0, -5.0, -10.0][index]
		var enemy := CharacterBody3D.new()
		enemy.name = "حارس القلعة"
		add_child(enemy)
		enemy.position = Vector3(randf_range(-5, 5), 0, z)
		enemy.set_meta("alive", true)
		enemy.set_meta("hp", 2)
		enemy.set_meta("attack_timer", 0.0)
		_build_enemy_armor(enemy, Color(0.43, 0.12, 0.11), false)
		var collider := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.42
		capsule.height = 2.1
		collider.shape = capsule
		collider.position.y = 1.0
		enemy.add_child(collider)
		enemies.append(enemy)

func _build_enemy_armor(enemy: CharacterBody3D, armor_color: Color, is_boss: bool) -> void:
	# هيئة بشرية مدرعة للحراس والزعيم بدلاً من الأشكال المكعبة البسيطة.
	var body := CapsuleMesh.new()
	body.radius = 0.36 if not is_boss else 0.40
	body.height = 1.30 if not is_boss else 1.38
	body.radial_segments = 12
	var body_mesh := MeshInstance3D.new()
	body_mesh.mesh = body
	body_mesh.position = Vector3(0, 1.12, 0)
	body_mesh.material_override = _mat(armor_color)
	enemy.add_child(body_mesh)
	var head := _mesh_sphere(Vector3(0, 1.98, 0), 0.29, Color(0.66, 0.44, 0.32))
	head.scale = Vector3(0.94, 1.08, 0.9)
	enemy.add_child(head)
	# خوذة حديدية مع حاجب وواقيات جانبية.
	var helmet := _mesh_sphere(Vector3(0, 2.20, 0.02), 0.32, Color(0.43, 0.46, 0.48))
	helmet.scale = Vector3(1.12, 0.78, 1.0)
	enemy.add_child(helmet)
	enemy.add_child(_mesh_box(Vector3(0, 2.08, -0.24), Vector3(0.58, 0.10, 0.20), Color(0.66, 0.61, 0.48)))
	enemy.add_child(_mesh_box(Vector3(-0.25, 1.91, 0.02), Vector3(0.11, 0.34, 0.18), Color(0.36, 0.39, 0.42)))
	enemy.add_child(_mesh_box(Vector3(0.25, 1.91, 0.02), Vector3(0.11, 0.34, 0.18), Color(0.36, 0.39, 0.42)))
	# صفائح الصدر والخصر مع حواف معدنية.
	enemy.add_child(_mesh_box(Vector3(0, 1.42, -0.27), Vector3(0.58, 0.42, 0.11), Color(0.57, 0.54, 0.46)))
	enemy.add_child(_mesh_box(Vector3(0, 1.12, -0.29), Vector3(0.62, 0.15, 0.12), Color(0.31, 0.30, 0.29)))
	enemy.add_child(_mesh_box(Vector3(0, 0.91, -0.20), Vector3(0.70, 0.25, 0.12), armor_color.darkened(0.18)))
	# أكتاف مدرعة وذراعان وساقان متصلتان بمحاور دوران.
	for side in [-1.0, 1.0]:
		var pauldron := _mesh_sphere(Vector3(side * 0.47, 1.68, 0), 0.25, Color(0.55, 0.52, 0.45))
		pauldron.scale = Vector3(1.2, 0.72, 1.0)
		enemy.add_child(pauldron)
		var arm := _make_limb_pivot(Vector3(side * 0.48, 1.52, 0), Vector3(0.21, 0.82, 0.25), armor_color)
		enemy.add_child(arm)
		var leg := _make_limb_pivot(Vector3(side * 0.19, 0.68, 0), Vector3(0.23, 0.68, 0.28), Color(0.25, 0.27, 0.30))
		enemy.add_child(leg)
		if side < 0.0:
			enemy.set_meta("left_arm", arm)
			enemy.set_meta("left_leg", leg)
		else:
			enemy.set_meta("right_arm", arm)
			enemy.set_meta("right_leg", leg)
		enemy.set_meta("anim_time", 0.0)
		enemy.set_meta("attack_anim", false)
	# سيف ودرع للحارس، وسيف أعرض للزعيم.
	var sword_length := 1.35 if is_boss else 1.05
	enemy.add_child(_mesh_box(Vector3(0.60, 1.15, -0.12), Vector3(0.11, sword_length, 0.10), Color(0.76, 0.80, 0.84)))
	enemy.add_child(_mesh_box(Vector3(0.60, 0.60, -0.12), Vector3(0.34, 0.12, 0.15), Color(0.36, 0.20, 0.10)))
	var shield := _mesh_box(Vector3(-0.58, 1.18, -0.12), Vector3(0.62, 0.82, 0.16), Color(0.22, 0.31, 0.39))
	enemy.add_child(shield)
	enemy.add_child(_mesh_box(Vector3(-0.58, 1.18, -0.215), Vector3(0.12, 0.48, 0.035), Color(0.80, 0.64, 0.24)))
	if is_boss:
		# عباءة داكنة وشارة ذهبية تميز الزعيم بصرياً.
		enemy.add_child(_mesh_box(Vector3(0, 1.28, 0.30), Vector3(0.78, 1.05, 0.10), Color(0.12, 0.08, 0.18)))
		enemy.add_child(_mesh_box(Vector3(0, 1.52, -0.35), Vector3(0.20, 0.20, 0.05), Color(0.95, 0.72, 0.18)))

func _make_limb_pivot(pos: Vector3, limb_size: Vector3, limb_color: Color) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = pos
	# أطراف أسطوانية ناعمة أقرب إلى شكل الذراع والساق البشري.
	var capsule := CapsuleMesh.new()
	capsule.radius = maxf(limb_size.x, limb_size.z) * 0.5
	capsule.height = limb_size.y
	capsule.radial_segments = 10
	var limb := MeshInstance3D.new()
	limb.mesh = capsule
	limb.position.y = -limb_size.y * 0.5
	limb.material_override = _mat(limb_color)
	pivot.add_child(limb)
	var joint := _mesh_sphere(Vector3(0, -limb_size.y + 0.02, 0), capsule.radius * 0.88, limb_color)
	pivot.add_child(joint)
	return pivot

func _animate_player(delta: float) -> void:
	if player == null:
		return
	var horizontal_speed := Vector2(player.velocity.x, player.velocity.z).length()
	var moving := horizontal_speed > 0.25 and player.is_on_floor()
	if is_instance_valid(shield_pivot):
		shield_pivot.rotation.z = lerpf(shield_pivot.rotation.z, -0.42 if is_blocking else 0.0, delta * 12.0)
		shield_pivot.position.z = lerpf(shield_pivot.position.z, -0.48 if is_blocking else -0.32, delta * 12.0)
	if moving:
		walk_time += delta * (10.0 if horizontal_speed > SPEED * 0.75 else 6.5)
		var stride := sin(walk_time) * (0.62 if horizontal_speed > SPEED * 0.75 else 0.38)
		left_leg_pivot.rotation.x = stride
		right_leg_pivot.rotation.x = -stride
		left_arm_pivot.rotation.x = -stride * 0.65
		right_arm_pivot.rotation.x = stride * 0.65
		player_body_mesh.position.y = 1.1 + absf(sin(walk_time * 2.0)) * 0.045
	else:
		left_leg_pivot.rotation.x = lerpf(left_leg_pivot.rotation.x, 0.0, delta * 9.0)
		right_leg_pivot.rotation.x = lerpf(right_leg_pivot.rotation.x, 0.0, delta * 9.0)
		left_arm_pivot.rotation.x = lerpf(left_arm_pivot.rotation.x, 0.0, delta * 9.0)
		right_arm_pivot.rotation.x = lerpf(right_arm_pivot.rotation.x, 0.0, delta * 9.0)
		player_body_mesh.position.y = lerpf(player_body_mesh.position.y, 1.1, delta * 9.0)

func _enemy_turn(enemy: CharacterBody3D, delta: float) -> void:
	var distance := enemy.global_position.distance_to(player.global_position)
	var attack_timer := maxf(0.0, float(enemy.get_meta("attack_timer", 0.0)) - delta)
	enemy.set_meta("attack_timer", attack_timer)
	if distance < 10.0 and distance > 1.8:
		var dir := (player.global_position - enemy.global_position).normalized()
		enemy.velocity.x = dir.x * 1.5
		enemy.velocity.z = dir.z * 1.5
		enemy.move_and_slide()
		var anim_time := float(enemy.get_meta("anim_time", 0.0)) + delta * 7.0
		enemy.set_meta("anim_time", anim_time)
		var stride := sin(anim_time) * 0.38
		var left_leg: Node3D = enemy.get_meta("left_leg")
		var right_leg: Node3D = enemy.get_meta("right_leg")
		var left_arm: Node3D = enemy.get_meta("left_arm")
		var right_arm: Node3D = enemy.get_meta("right_arm")
		left_leg.rotation.x = stride
		right_leg.rotation.x = -stride
		left_arm.rotation.x = -stride * 0.55
		right_arm.rotation.x = stride * 0.55
	elif distance <= 1.8:
		enemy.velocity.x = 0
		enemy.velocity.z = 0
		if attack_timer <= 0.0 and health > 0:
			var incoming_damage := 20 if enemy.get_meta("boss", false) else 10
			_animate_enemy_attack(enemy)
			if is_blocking:
				incoming_damage = maxi(1, int(ceil(float(incoming_damage) * 0.25)))
				_play_shield_sound()
			health = maxi(0, health - incoming_damage)
			enemy.set_meta("attack_timer", 1.2)
			_trigger_camera_shake(0.2, 0.22)
			if health <= 0:
				_set_message("سقط المحارب! اضغط إعادة المحاولة للبدء من جديد")
			elif is_blocking:
				_set_message("🛡 صدّيت الضربة! الدرع خفّض الضرر")
			else:
				_set_message("تعرضت لضربة! ابتعد عن الحراس")
			_update_hud()

func _animate_enemy_attack(enemy: CharacterBody3D) -> void:
	if enemy.get_meta("attack_anim", false):
		return
	enemy.set_meta("attack_anim", true)
	var arm: Node3D = enemy.get_meta("right_arm")
	var attack_tween := create_tween()
	attack_tween.tween_property(arm, "rotation", Vector3(-1.0, 0, -0.18), 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	attack_tween.tween_property(arm, "rotation", Vector3.ZERO, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	attack_tween.tween_callback(func(): enemy.set_meta("attack_anim", false) if is_instance_valid(enemy) else null)

func _try_attack() -> void:
	if attack_cooldown > 0.0 or player == null:
		return
	if stamina < 18.0:
		_set_message("⚡ طاقتك لا تكفي للهجوم! انتظر حتى تستعيدها.")
		return
	stamina = maxf(0.0, stamina - 18.0)
	stamina_regen_delay = 0.6
	attack_cooldown = 0.55
	_play_sword_sound()
	_trigger_camera_shake(0.07, 0.10)
	if is_instance_valid(sword_flash):
		sword_flash.scale = Vector3.ZERO
		var flash_tween := create_tween()
		flash_tween.tween_property(sword_flash, "scale", Vector3.ONE * 1.35, 0.08)
		flash_tween.tween_property(sword_flash, "scale", Vector3.ZERO, 0.16)
	# حركة ضربة سيف مرئية ثم عودة السيف لوضع الاستعداد
	if is_instance_valid(sword_mesh) and is_instance_valid(sword_hilt):
		var swing := create_tween()
		swing.set_parallel(true)
		swing.tween_property(sword_mesh, "rotation_degrees", Vector3(0, 0, -105), 0.11).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		swing.tween_property(sword_hilt, "rotation_degrees", Vector3(0, 0, -105), 0.11).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		swing.tween_property(right_arm_pivot, "rotation", Vector3(-0.85, 0, -0.28), 0.11)
		swing.tween_property(player_body_mesh, "rotation", Vector3(0.08, 0.18, 0), 0.11)
		swing.chain().tween_property(sword_mesh, "rotation_degrees", Vector3.ZERO, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		swing.parallel().tween_property(sword_hilt, "rotation_degrees", Vector3.ZERO, 0.22)
		swing.parallel().tween_property(right_arm_pivot, "rotation", Vector3.ZERO, 0.22)
		swing.parallel().tween_property(player_body_mesh, "rotation", Vector3.ZERO, 0.22)
		swing.parallel().tween_property(left_arm_pivot, "rotation", Vector3(0.18, 0, 0.12), 0.12)
		swing.chain().tween_property(left_arm_pivot, "rotation", Vector3.ZERO, 0.22)
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy.get_meta("alive", true):
			if player.global_position.distance_to(enemy.global_position) < 3.0:
				var hp: int = int(enemy.get_meta("hp")) - 1
				enemy.set_meta("hp", hp)
				_spawn_hit_effect(enemy.global_position + Vector3(0, 1.1, 0))
				_trigger_camera_shake(0.14, 0.16)
				if hp <= 0:
					enemy.set_meta("alive", false)
					enemy.queue_free()
					if enemy.get_meta("boss", false):
						_set_message("هزمت زعيم القلعة! توجه إلى الراية الثانية.")
					else:
						_set_message("أسقطت أحد حراس القلعة!")
				else:
					enemy.scale *= 0.88
					_set_message("ضربة ناجحة! تابع الهجوم")
				break

func _trigger_camera_shake(power: float, duration: float) -> void:
	camera_shake_power = power
	camera_shake_time = maxf(camera_shake_time, duration)

func _spawn_hit_effect(world_position: Vector3) -> void:
	var effect := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.22
	sphere.height = 0.44
	effect.mesh = sphere
	var material := _mat(Color(1.0, 0.62, 0.12))
	material.emission_enabled = true
	material.emission = Color(1.0, 0.32, 0.04)
	material.emission_energy_multiplier = 2.5
	effect.material_override = material
	effect.position = world_position
	add_child(effect)
	var impact_tween := create_tween()
	impact_tween.tween_property(effect, "scale", Vector3.ONE * 2.2, 0.12)
	impact_tween.tween_callback(func(): effect.queue_free())

func _all_enemies_defeated() -> bool:
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy.get_meta("alive", true):
			return false
	return true

func _build_camera() -> void:
	camera_pivot = Node3D.new()
	add_child(camera_pivot)
	camera_pivot.position = Vector3(0, 2, 0)
	camera_node = Camera3D.new()
	camera_node.position = Vector3(0, 4.5, 9.5)
	camera_pivot.add_child(camera_node)
	camera_node.look_at(camera_pivot.to_global(Vector3(0, -0.2, -6.0)), Vector3.UP)
	camera_node.make_current()

func _build_audio() -> void:
	sword_audio = AudioStreamPlayer.new()
	sword_audio.name = "صوت ضربة السيف"
	sword_audio.volume_db = -7.0
	sword_audio.stream = _make_sound_effect(0.28, 720.0, 170.0, 0.72)
	add_child(sword_audio)
	shield_audio = AudioStreamPlayer.new()
	shield_audio.name = "صوت اصطدام الدرع"
	shield_audio.volume_db = -5.0
	shield_audio.stream = _make_sound_effect(0.32, 980.0, 520.0, 0.12)
	add_child(shield_audio)

func _start_battle_music() -> void:
	music_audio = AudioStreamPlayer.new()
	music_audio.name = "موسيقى المعركة الملحمية"
	music_audio.volume_db = -19.0
	music_audio.stream = _make_battle_music()
	add_child(music_audio)
	music_audio.play()

func _make_battle_music() -> AudioStreamWAV:
	var sample_rate := 22050
	var duration := 8.0
	var sample_count := int(sample_rate * duration)
	var audio_data := PackedByteArray()
	audio_data.resize(sample_count * 2)
	var chord_roots := [110.0, 130.81, 146.83, 98.0]
	var melody := [220.0, 261.63, 293.66, 261.63, 196.0, 220.0, 246.94, 220.0]
	for i in range(sample_count):
		var t := float(i) / float(sample_rate)
		var chord_index := mini(3, int(t / 2.0))
		var beat_index := int(t * 2.0) % 8
		var root: float = chord_roots[chord_index]
		var pad := sin(TAU * root * t) * 0.22
		pad += sin(TAU * root * 1.5 * t) * 0.10
		pad += sin(TAU * root * 2.0 * t) * 0.06
		var beat_phase := fposmod(t, 0.5)
		var note_envelope := exp(-beat_phase * 5.0)
		var lead := sin(TAU * melody[beat_index] * t) * note_envelope * 0.13
		var low_pulse := sin(TAU * (root * 0.5) * t) * exp(-beat_phase * 3.0) * 0.12
		var edge_fade := minf(1.0, minf(t * 50.0, (duration - t) * 50.0))
		var sample := clampf((pad + lead + low_pulse) * edge_fade, -1.0, 1.0)
		var packed_sample := int(round(sample * 32767.0)) & 0xffff
		audio_data[i * 2] = packed_sample & 0xff
		audio_data[i * 2 + 1] = (packed_sample >> 8) & 0xff
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	stream.data = audio_data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = sample_count
	return stream

func _make_sound_effect(duration: float, start_frequency: float, end_frequency: float, noise_amount: float) -> AudioStreamWAV:
	var sample_rate := 22050
	var sample_count := int(sample_rate * duration)
	var audio_data := PackedByteArray()
	audio_data.resize(sample_count * 2)
	for i in range(sample_count):
		var t := float(i) / float(sample_rate)
		var progress := float(i) / float(maxi(1, sample_count - 1))
		var frequency := lerpf(start_frequency, end_frequency, progress)
		var envelope := minf(1.0, t * 35.0) * pow(1.0 - progress, 2.2)
		var tone := sin(TAU * frequency * t) * (1.0 - noise_amount)
		var noise := randf_range(-1.0, 1.0) * noise_amount
		var sample := clampf((tone + noise) * envelope * 0.42, -1.0, 1.0)
		var packed_sample := int(round(sample * 32767.0)) & 0xffff
		audio_data[i * 2] = packed_sample & 0xff
		audio_data[i * 2 + 1] = (packed_sample >> 8) & 0xff
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	stream.data = audio_data
	return stream

func _play_sword_sound() -> void:
	if is_instance_valid(sword_audio):
		sword_audio.stop()
		sword_audio.play()

func _play_shield_sound() -> void:
	if is_instance_valid(shield_audio):
		shield_audio.stop()
		shield_audio.play()

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := VBoxContainer.new()
	panel.position = Vector2(18, 16)
	layer.add_child(panel)
	health_label = Label.new()
	health_label.text = "المحارب الأسطوري"
	health_label.add_theme_font_size_override("font_size", 24)
	panel.add_child(health_label)
	message_label = Label.new()
	message_label.text = "اقتحم القلعة!"
	message_label.add_theme_font_size_override("font_size", 18)
	panel.add_child(message_label)
	stamina_label = Label.new()
	stamina_label.text = "⚡ طاقة المحارب"
	stamina_label.add_theme_font_size_override("font_size", 16)
	panel.add_child(stamina_label)
	stamina_bar = ProgressBar.new()
	stamina_bar.min_value = 0.0
	stamina_bar.max_value = 100.0
	stamina_bar.value = stamina
	stamina_bar.show_percentage = false
	stamina_bar.custom_minimum_size = Vector2(220, 16)
	stamina_fill_style = StyleBoxFlat.new()
	stamina_fill_style.bg_color = Color(0.12, 0.72, 0.42)
	stamina_bar.add_theme_stylebox_override("fill", stamina_fill_style)
	var stamina_background := StyleBoxFlat.new()
	stamina_background.bg_color = Color(0.12, 0.14, 0.18)
	stamina_bar.add_theme_stylebox_override("background", stamina_background)
	panel.add_child(stamina_bar)
	# عصا تحكم تناظرية يسار الشاشة: حركة حرة في جميع الاتجاهات.
	joystick_control = Control.new()
	joystick_control.name = "عصا الحركة باللمس"
	joystick_control.anchor_left = 0.0
	joystick_control.anchor_top = 1.0
	joystick_control.anchor_right = 0.0
	joystick_control.anchor_bottom = 1.0
	joystick_control.offset_left = 24
	joystick_control.offset_top = -184
	joystick_control.offset_right = 184
	joystick_control.offset_bottom = -24
	joystick_control.mouse_filter = Control.MOUSE_FILTER_STOP
	joystick_control.gui_input.connect(_on_joystick_gui_input)
	layer.add_child(joystick_control)
	var joystick_base := Panel.new()
	joystick_base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var base_style := StyleBoxFlat.new()
	base_style.bg_color = Color(0.08, 0.12, 0.17, 0.48)
	base_style.border_color = Color(0.78, 0.83, 0.88, 0.75)
	base_style.set_border_width_all(3)
	base_style.set_corner_radius_all(80)
	joystick_base.add_theme_stylebox_override("panel", base_style)
	joystick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joystick_control.add_child(joystick_base)
	joystick_knob = Panel.new()
	joystick_knob.size = Vector2(66, 66)
	joystick_knob.position = Vector2(47, 47)
	var knob_style := StyleBoxFlat.new()
	knob_style.bg_color = Color(0.72, 0.78, 0.84, 0.82)
	knob_style.border_color = Color(1, 1, 1, 0.9)
	knob_style.set_border_width_all(2)
	knob_style.set_corner_radius_all(40)
	joystick_knob.add_theme_stylebox_override("panel", knob_style)
	joystick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joystick_control.add_child(joystick_knob)
	# أزرار القتال على يمين الشاشة لتبقى بعيدة عن عصا الحركة.
	var controls := GridContainer.new()
	controls.columns = 2
	controls.anchor_left = 1.0
	controls.anchor_top = 1.0
	controls.anchor_right = 1.0
	controls.anchor_bottom = 1.0
	controls.offset_left = -194
	controls.offset_top = -148
	controls.offset_right = -12
	controls.offset_bottom = -12
	controls.add_theme_constant_override("h_separation", 6)
	controls.add_theme_constant_override("v_separation", 6)
	layer.add_child(controls)
	_add_button(controls, "قفز", func(): jump_requested = true, func(): pass)
	_add_button(controls, "⚔ هجوم", func(): attack_requested = true, func(): pass)
	_add_button(controls, "🛡 صد", func(): shield_button_down = true, func(): shield_button_down = false)
	_add_button(controls, "ركض", func(): run_button_down = true, func(): run_button_down = false)
	_add_button(controls, "إعادة", func(): get_tree().reload_current_scene(), func(): pass)

func _add_button(parent: Control, title: String, down: Callable, up: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = Vector2(86, 58)
	button.add_theme_font_size_override("font_size", 22)
	parent.add_child(button)
	button.button_down.connect(down)
	button.button_up.connect(up)

func _update_hud() -> void:
	if health_label:
		health_label.text = "❤️ صحة المحارب: %d" % health
	if stamina_bar:
		stamina_bar.value = stamina
		if stamina <= 25.0:
			stamina_fill_style.bg_color = Color(0.95, 0.18, 0.16)
		elif stamina <= 50.0:
			stamina_fill_style.bg_color = Color(1.0, 0.68, 0.12)
		else:
			stamina_fill_style.bg_color = Color(0.12, 0.72, 0.42)
	if stamina_label:
		if stamina <= 25.0:
			stamina_label.text = "⚠ طاقة منخفضة: %d / 100" % int(round(stamina))
		elif stamina <= 50.0:
			stamina_label.text = "⚡ الطاقة متوسطة: %d / 100" % int(round(stamina))
		else:
			stamina_label.text = "⚡ الطاقة: %d / 100" % int(round(stamina))
	if message_label and not captured and _all_enemies_defeated():
		message_label.text = "كل الحراس سقطوا! اقترب من راية القلعة."

func _set_message(text: String) -> void:
	if message_label:
		message_label.text = text

func _box(label: String, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = label
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.position = pos
	mesh.material_override = _mat(color)
	add_child(mesh)
	return mesh

func _mesh_box(pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.position = pos
	mesh.material_override = _mat(color)
	return mesh

func _mesh_sphere(pos: Vector3, radius: float, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.0
	mesh.mesh = shape
	mesh.position = pos
	mesh.material_override = _mat(color)
	return mesh

func _mat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	# خامات مطفية أقرب للحجر والجلد والمعادن المعتّقة، مع لمعان محدود.
	material.roughness = 0.92
	material.metallic = 0.02
	material.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	material.disable_receive_shadows = false
	return material
