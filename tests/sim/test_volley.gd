extends GutTest
## Volley merging (ARCHITECTURE.md 4.9): shots of one unit type fired into one enemy column in
## one step beyond volley.merge_threshold add their damage to the last bullet of that cell.


func test_a_new_projectile_is_a_single_shot() -> void:
	var p := ProjectileStore.new()
	var i := p.add(0, 0.0, 0.0, 20.0, 0.1, 10.0, 10.0)
	assert_eq(p.visual_count[i], 1)


func test_visual_count_moves_with_its_projectile_on_remove() -> void:
	var p := ProjectileStore.new()
	p.add(0, 0.0, 0.0, 20.0, 0.1, 10.0, 10.0)
	var last := p.add(0, 1.0, 0.0, 20.0, 0.1, 10.0, 10.0)
	p.visual_count[last] = 5
	p.remove(0)
	assert_eq(p.count, 1)
	assert_eq(p.visual_count[0], 5)
