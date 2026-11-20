class_name StarshipMissile
extends CombatProjectile
## Bounded steering over the framework's continuous swept collision delivery.
var target_ref:StringName
var turn_rate:float = 2
func _physics_process(delta:float) -> void:
	if SKEntityManager.instance and target_ref != &"":
		var actor:SKEntity=SKEntityManager.instance.get_entity(target_ref)
		var ship:StarshipComponent=actor.get_node_or_null("StarshipComponent") if actor else null
		if ship and not ship.dead:
			var direction:Vector3=actor.position-global_position
			if not direction.is_zero_approx():
				velocity=velocity.move_toward(direction.normalized()*speed,speed*turn_rate*maxf(0,delta))
				if not velocity.is_zero_approx(): velocity=velocity.normalized()*speed
		else: target_ref=&""
	super._physics_process(delta)
