func _ready():
	var lit = false
	log("lit = {lit}")

func _on_select_0():
	lit = (not lit)
	pointer_set("float4", "/materials/0/pbrMetallicRoughness/baseColorFactor", select(lit, float4(1.0, 0.8, 0.2, 1.0), float4(0.2, 0.2, 0.2, 1.0)))
	log("lit = {lit}")

