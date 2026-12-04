extends Node2D

signal destroyed

@export var horror_spore_color := Color(0.86, 0.24, 0.29, 0.32)

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var fog_area: Area2D = $FogArea
@onready var fog: CPUParticles2D = $FogArea/RedFog
var is_dead: bool = false

func _ready() -> void:
	add_to_group("enemy")
	add_to_group("bloom_enemy")
	sprite.animation_finished.connect(_on_animation_finished)
	var fog_circle: CircleShape2D = $FogArea/CollisionShape2D.shape
	fog.emission_sphere_radius = fog_circle.radius

func is_player_in_fog(player: CharacterBody2D) -> bool:
	return not is_dead and fog_area.overlaps_body(player)

func enter_horror_mode() -> void:
	if not is_dead:
		fog.color = horror_spore_color

func take_attack() -> void:
	if is_dead:
		return
	is_dead = true
	fog.emitting = false
	fog_area.set_deferred("monitoring", false)
	destroyed.emit()
	sprite.play("death")
	$DeathSound.play()

func _on_animation_finished() -> void:
	if sprite.animation == &"death":
		sprite.pause()
		remove_from_group("bloom_enemy")

