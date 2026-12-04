extends CharacterBody2D

signal died

const ATTACK_RANGE: float = 180.0
const AttackBinding = preload("res://attack_binding.gd")
const FOG_EFFECT_HEALTH_THRESHOLD: float = 0.9

@export var speed: float = 750.0
@export var gravity: float = 1400.0
@export var jump_velocity: float = 790.0
## Seconds after walking off a ledge during which a jump is still allowed.
@export_range(0.0, 0.3, 0.01) var coyote_time: float = 0.20
const PLAYER_RADIUS: float = 51.0
const PLAYER_FOOT_EXTENT: float = 51.0
@export var world_size := Vector2(6400.0, 1080.0)
@export var spawn_run_distance: float = 120.0
@export var spawn_run_speed: float = 300.0
@export var starts_armed: bool = false
@export var attack_prompt_bloom: Node2D
@export var attack_prompt_distance: float = 320.0
@export_range(1.0, 100.0, 1.0) var fog_damage_per_second: float = 20.0

var spawn_start: Vector2
var is_spawning: bool = true
var is_respawning: bool = false
var is_jumping: bool = false
var coyote_time_remaining: float = 0.0
var is_attacking: bool = false
var has_weapon: bool = false
var knockback_velocity_x: float = 0.0
var level_elapsed: float = 0.0
var is_level_complete: bool = false
var is_entering_portal: bool = false
var portal_walk_velocity: float = 0.0
var attack_prompt_float: Tween
var fog_blotch_spread: float = 0.0
var fog_vignette_progress: float = 0.0
var is_in_bloom_fog: bool = false

@onready var player_sprite: AnimatedSprite2D = $Sprite2D
@onready var follow_camera: Camera2D = $Camera2D
@onready var resting_camera_offset: Vector2 = follow_camera.offset
@onready var death_screen_layer: CanvasLayer = $DeathScreenLayer
@onready var attack_prompt_anchor: Node2D = $AttackPromptAnchor
@onready var attack_prompt: Label = $AttackPromptAnchor/AttackPrompt
@onready var attack_prompt_forward_distance: float = absf(attack_prompt_anchor.position.x)
@onready var health_bar: ProgressBar = $HealthHUD/HealthBar
@onready var fog_blotches: ColorRect = $HealthHUD/FogBlotches
@onready var fog_blotch_material: ShaderMaterial = fog_blotches.material

func _ready() -> void:
	add_to_group("player")
	attack_prompt.text = "%s to attack" % AttackBinding.display_text()
	has_weapon = starts_armed
	spawn_start = position
	# Keep the camera in the player's interpolated transform hierarchy so its
	# view and the rendered player always use the same 2D interpolation.
	follow_camera.set_as_top_level(false)
	follow_camera.position_smoothing_enabled = false
	follow_camera.position = Vector2.ZERO
	reset_physics_interpolation()
	player_sprite.play("idle_armed" if has_weapon else "idle")

func equip_weapon() -> void:
	has_weapon = true
	_show_attack_prompt()
	if is_jumping:
		var jump_frame := player_sprite.frame
		player_sprite.play("jump_armed")
		player_sprite.frame = mini(jump_frame, 2)
		return
	if player_sprite.animation == &"run":
		player_sprite.play("run_armed")
	else:
		player_sprite.play("idle_armed")

func _show_attack_prompt() -> void:
	attack_prompt.show()
	if attack_prompt_float != null:
		return
	attack_prompt_float = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS).set_loops()
	attack_prompt_float.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	attack_prompt_float.tween_property(attack_prompt, "position", attack_prompt.position + Vector2(3.0, -5.0), 1.2)
	attack_prompt_float.tween_property(attack_prompt, "position", attack_prompt.position, 1.2)

func _unhandled_input(event: InputEvent) -> void:
	if not has_weapon:
		return
	if (event is InputEventMouseButton and event.is_action_pressed(&"attack")) or Input.is_action_just_pressed_by_event(&"attack", event):
		_attack()

func _attack() -> void:
	if not has_weapon or is_attacking or is_respawning or is_spawning or is_level_complete or is_entering_portal:
		return
	is_attacking = true
	attack_prompt.hide()
	player_sprite.play("attack_armed")
	for enemy in get_tree().get_nodes_in_group("enemy"):
		if enemy is Node2D and global_position.distance_to(enemy.global_position) <= ATTACK_RANGE:
			if enemy.has_method("take_attack"):
				enemy.take_attack()
			else:
				enemy.queue_free()

func _physics_process(_delta: float) -> void:
	if attack_prompt.visible:
		attack_prompt_anchor.position.x = attack_prompt_forward_distance * (-1.0 if player_sprite.flip_h else 1.0)
	if is_respawning or is_level_complete:
		return
	if is_entering_portal:
		_update_fog_blotches(false, _delta)
		velocity.x = portal_walk_velocity
		if is_on_floor():
			velocity.y = 0.0
		velocity.y += gravity * _delta
		_move_with_landing_sound()
		return
	level_elapsed += _delta
	if is_spawning:
		var remaining_distance := spawn_start.x + spawn_run_distance - position.x
		player_sprite.flip_h = false
		player_sprite.play("run_armed" if has_weapon else "run")
		velocity.x = minf(spawn_run_speed, maxf(remaining_distance, 0.0) / _delta)
		velocity.y += gravity * _delta
		_move_with_landing_sound()
		if position.x >= spawn_start.x + spawn_run_distance - 0.01 or is_on_wall():
			is_spawning = false
			velocity.x = 0.0
			player_sprite.play("idle_armed" if has_weapon else "idle")
		return

	is_in_bloom_fog = _is_in_bloom_fog()
	if is_in_bloom_fog:
		health_bar.value -= fog_damage_per_second * _delta
	elif health_bar.value < health_bar.max_value:
		health_bar.value += fog_damage_per_second * _delta
	_update_fog_blotches(is_fog_effect_active(), _delta)
	if health_bar.value <= 0.0:
		_respawn()
		return

	if is_attacking and not player_sprite.is_playing():
		is_attacking = false
		if is_jumping:
			player_sprite.play("jump_armed")
			player_sprite.frame = 2
			player_sprite.pause()

	var horizontal_direction := Input.get_axis("move_left", "move_right")
	if horizontal_direction != 0.0:
		player_sprite.flip_h = horizontal_direction < 0.0
	if not is_jumping and not is_attacking:
		var movement_animation := "run" if horizontal_direction != 0.0 else "idle"
		if has_weapon:
			movement_animation += "_armed"
		player_sprite.play(movement_animation)
	knockback_velocity_x = move_toward(knockback_velocity_x, 0.0, 1800.0 * _delta)
	velocity.x = horizontal_direction * speed + knockback_velocity_x
	var was_grounded := is_on_floor()
	if was_grounded:
		velocity.y = 0.0
	else:
		velocity.y += gravity * _delta
	if (was_grounded or coyote_time_remaining > 0.0) and Input.is_action_just_pressed("jump"):
		velocity.y = -jump_velocity
		is_jumping = true
		coyote_time_remaining = 0.0
		if not is_attacking:
			player_sprite.play("jump_armed" if has_weapon else "jump")
	else:
		coyote_time_remaining = maxf(coyote_time_remaining - _delta, 0.0)
	_move_with_landing_sound()
	if is_on_floor():
		coyote_time_remaining = 0.0
	elif was_grounded and not is_jumping:
		coyote_time_remaining = coyote_time
	if is_jumping and is_on_floor():
		is_jumping = false
		if not is_attacking:
			var landing_animation := "run" if horizontal_direction != 0.0 else "idle"
			if has_weapon:
				landing_animation += "_armed"
			player_sprite.play(landing_animation)
	for collision_index in get_slide_collision_count():
		var collider := get_slide_collision(collision_index).get_collider() as Node
		if collider != null and collider.is_in_group("enemy"):
			var push_direction := signf(global_position.x - collider.global_position.x)
			if push_direction == 0.0:
				push_direction = -signf(velocity.x)
			knockback_velocity_x = push_direction * 350.0
	position.x = clampf(position.x, PLAYER_RADIUS, world_size.x - PLAYER_RADIUS)
	if is_instance_valid(attack_prompt_bloom):
		if has_weapon and not is_attacking and not attack_prompt_bloom.is_dead and global_position.distance_to(attack_prompt_bloom.global_position) <= attack_prompt_distance:
			_show_attack_prompt()
		else:
			attack_prompt.hide()
	if position.y > world_size.y + PLAYER_RADIUS:
		_respawn()

func is_fog_effect_active() -> bool:
	return is_in_bloom_fog and health_bar.value <= health_bar.max_value * FOG_EFFECT_HEALTH_THRESHOLD

func _is_in_bloom_fog() -> bool:
	for bloom in get_tree().get_nodes_in_group("bloom_enemy"):
		if bloom.is_player_in_fog(self):
			return true
	return false

func _update_fog_blotches(exposed: bool, delta: float) -> void:
	var exposure_health := health_bar.max_value * FOG_EFFECT_HEALTH_THRESHOLD
	var effect_strength := clampf(1.0 - health_bar.value / exposure_health, 0.0, 1.0)
	if is_entering_portal:
		effect_strength = move_toward(fog_vignette_progress, 0.0, fog_damage_per_second * delta / exposure_health)
	_set_fog_overlay(effect_strength, effect_strength)
	if exposed:
		var phase := level_elapsed * TAU
		var shake := Vector2(sin(phase * 9.0) + 0.35 * sin(phase * 14.0), sin(phase * 11.0))
		follow_camera.offset = resting_camera_offset + shake * 5.0 * smoothstep(0.0, 0.5, fog_blotch_spread)
	else:
		follow_camera.offset = resting_camera_offset

func _set_fog_overlay(spread: float, vignette: float) -> void:
	if fog_blotch_spread == spread and fog_vignette_progress == vignette:
		return
	fog_blotch_spread = spread
	fog_vignette_progress = vignette
	fog_blotches.visible = spread > 0.0 or vignette > 0.0
	fog_blotch_material.set_shader_parameter("spread", spread)
	fog_blotch_material.set_shader_parameter("vignette_progress", vignette)

func _move_with_landing_sound() -> void:
	var was_grounded := is_on_floor()
	var falling_speed := velocity.y
	move_and_slide()
	# Ignore floor snapping and tiny bumps while walking over level geometry.
	if not was_grounded and is_on_floor() and falling_speed > 80.0:
		$GrassFootsteps.stop()
		$LandingThump.play()

func enter_end_portal(destination: Vector2) -> void:
	if is_entering_portal or is_level_complete or is_respawning:
		return
	is_entering_portal = true
	is_in_bloom_fog = false
	is_attacking = false
	is_jumping = false
	velocity.x = 0.0
	knockback_velocity_x = 0.0
	attack_prompt.hide()
	# Keep ramp/floor collisions; the portal physics branch skips world bounds.
	portal_walk_velocity = (destination.x - global_position.x) / 0.9
	player_sprite.flip_h = destination.x < global_position.x
	player_sprite.play("run_armed" if has_weapon else "run")
	var entry := create_tween().set_parallel(true)
	entry.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	entry.tween_property(player_sprite, "modulate:a", 0.0, 0.45).set_delay(0.45)
	await entry.finished
	player_sprite.hide()
	complete_level()

func complete_level() -> void:
	if is_level_complete:
		return
	is_level_complete = true
	velocity = Vector2.ZERO
	get_tree().call_group("game_screens", "show_completion", level_elapsed)

func _respawn() -> void:
	if is_respawning:
		return

	is_respawning = true
	is_in_bloom_fog = false
	if is_instance_valid(attack_prompt_bloom):
		attack_prompt.hide()
	coyote_time_remaining = 0.0
	died.emit()
	get_tree().call_group("bloom_enemy", "enter_horror_mode")
	is_jumping = false
	is_attacking = false
	velocity = Vector2.ZERO
	knockback_velocity_x = 0.0
	player_sprite.play("idle_armed" if has_weapon else "idle")
	get_tree().paused = true
	death_screen_layer.visible = true
	await get_tree().create_timer(0.5, true).timeout

	global_position = spawn_start
	health_bar.value = health_bar.max_value
	_set_fog_overlay(0.0, 0.0)
	follow_camera.offset = resting_camera_offset
	velocity = Vector2.ZERO
	is_spawning = true
	reset_physics_interpolation()
	death_screen_layer.visible = false
	get_tree().paused = false
	is_respawning = false
