class_name Spring
extends RefCounted
## Damped harmonic spring (semi-implicit Euler). Used for presses, ears, tails and
## anything that should overshoot and settle instead of tweening linearly.
##   var s := Spring.new(420, 22)
##   s.target = 1.0
##   value = s.step(delta)

var value := 0.0
var velocity := 0.0
var target := 0.0
var stiffness := 420.0
var damping := 22.0


func _init(k := 420.0, d := 22.0, start := 0.0) -> void:
	stiffness = k
	damping = d
	value = start
	target = start


func step(delta: float) -> float:
	# sub-step so big frame hitches never explode the spring
	var steps := clampi(ceili(delta / 0.008), 1, 8)
	var h := delta / steps
	for i in steps:
		var force := (target - value) * stiffness - velocity * damping
		velocity += force * h
		value += velocity * h
	return value


func kick(impulse: float) -> void:
	velocity += impulse


func at_rest(eps := 0.001) -> bool:
	return absf(target - value) < eps and absf(velocity) < eps
