func msf_may_write(a0, a1):
	return any([
		given(func(v0): return [type_match(a0, v0), type_match(a1, &"yes"), msf_admin(v0, &"yes")]),
	])

func msf_admin(a0, a1):
	return any([
		[type_match(a0, 1), type_match(a1, &"yes")],
	])

func msf_type_violation(a0, a1, a2, a3, a4, a5):
	return any([
		given(func(v0, v1, v2, v3): return [type_match(a0, 71), type_match(a1, v0), type_match(a2, 71), type_match(a3, v1), type_match(a4, v2), type_match(a5, &"Type_bType must be greater than or equal to its parent's Type_bType"), msf_type(v0, v3), type_match(math_lt(v3, v1), true)]),
		given(func(v0, v1, v2, v4): return [type_match(a0, 71), type_match(a1, v0), type_match(a2, 71), type_match(a3, v1), type_match(a4, v2), type_match(a5, &"Type_bSubtype must be greater than its parent's Type_bType"), msf_type(v0, v1), msf_subtype(v0, v4), type_match(math_le(v2, v4), true)]),
		given(func(v0, v1, v2, v3): return [type_match(a0, 72), type_match(a1, v0), type_match(a2, 72), type_match(a3, v1), type_match(a4, v2), type_match(a5, &"Type_bType must be greater than or equal to its parent's Type_bType"), msf_type(v0, v3), type_match(math_lt(v3, v1), true)]),
		given(func(v0, v1, v2, v4): return [type_match(a0, 72), type_match(a1, v0), type_match(a2, 72), type_match(a3, v1), type_match(a4, v2), type_match(a5, &"Type_bSubtype must be greater than its parent's Type_bType"), msf_type(v0, v1), msf_subtype(v0, v4), type_match(math_le(v2, v4), true)]),
		given(func(v0, v1, v2, v3): return [type_match(a0, 71), type_match(a1, v0), type_match(a2, 72), type_match(a3, v1), type_match(a4, v2), type_match(a5, &"Parent's Type_bType must be equal to SURFACE when its parent's class is RMCOBJECT"), msf_type(v0, v3), type_match(math_eq(v3, 20), false)]),
		given(func(v0, v1, v2, v3): return [type_match(a0, 72), type_match(a1, v0), type_match(a2, 73), type_match(a3, v1), type_match(a4, v2), type_match(a5, &"Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT"), msf_type(v0, v3), type_match(math_eq(v3, 11), false)]),
	])

func msf_type(a0, a1):
	return any([
		[type_match(a0, &"71:00000000000000000001"), type_match(a1, 12)],
		[type_match(a0, &"71:00000000000000000002"), type_match(a1, 20)],
		[type_match(a0, &"72:00000000000000000001"), type_match(a1, 3)],
		[type_match(a0, &"72:00000000000000000002"), type_match(a1, 11)],
		[type_match(a0, &"73:00000000000000000001"), type_match(a1, 1)],
		[type_match(a0, &"73:00000000000000000002"), type_match(a1, 2)],
	])

func msf_subtype(a0, a1):
	return any([
		[type_match(a0, &"71:00000000000000000001"), type_match(a1, 0)],
		[type_match(a0, &"71:00000000000000000002"), type_match(a1, 0)],
		[type_match(a0, &"72:00000000000000000001"), type_match(a1, 0)],
		[type_match(a0, &"72:00000000000000000002"), type_match(a1, 0)],
		[type_match(a0, &"73:00000000000000000001"), type_match(a1, 0)],
		[type_match(a0, &"73:00000000000000000002"), type_match(a1, 0)],
	])

func msf_lists(a0, a1):
	return any([
		given(func(v0): return [type_match(a0, v0), type_match(a1, 71), msf_class(v0, 70)]),
		given(func(v0): return [type_match(a0, v0), type_match(a1, 72), msf_class(v0, 70)]),
		given(func(v0): return [type_match(a0, v0), type_match(a1, 73), msf_class(v0, 70)]),
		given(func(v0): return [type_match(a0, v0), type_match(a1, 72), msf_class(v0, 71), msf_type(v0, 20)]),
		given(func(v0, v3): return [type_match(a0, v0), type_match(a1, 71), msf_class(v0, 71), msf_type(v0, v3), type_match(math_eq(v3, 20), false)]),
		given(func(v0): return [type_match(a0, v0), type_match(a1, 73), msf_class(v0, 72), msf_type(v0, 11)]),
		given(func(v0, v3): return [type_match(a0, v0), type_match(a1, 72), msf_class(v0, 72), msf_type(v0, v3), type_match(math_eq(v3, 11), false)]),
		given(func(v0): return [type_match(a0, v0), type_match(a1, 73), msf_class(v0, 73)]),
	])

func msf_class(a0, a1):
	return any([
		[type_match(a0, &"70:00000000000000000001"), type_match(a1, 70)],
		[type_match(a0, &"71:00000000000000000001"), type_match(a1, 71)],
		[type_match(a0, &"71:00000000000000000002"), type_match(a1, 71)],
		[type_match(a0, &"72:00000000000000000001"), type_match(a1, 72)],
		[type_match(a0, &"72:00000000000000000002"), type_match(a1, 72)],
		[type_match(a0, &"73:00000000000000000001"), type_match(a1, 73)],
		[type_match(a0, &"73:00000000000000000002"), type_match(a1, 73)],
	])

func msf_descendant(a0, a1):
	return any([
		given(func(v0, v1): return [type_match(a0, v0), type_match(a1, v1), msf_parent(v1, v0)]),
		given(func(v0, v1, v2): return [type_match(a0, v0), type_match(a1, v1), msf_parent(v2, v0), msf_descendant(v2, v1)]),
	])

func msf_parent(a0, a1):
	return any([
		[type_match(a0, &"71:00000000000000000001"), type_match(a1, &"70:00000000000000000001")],
		[type_match(a0, &"71:00000000000000000002"), type_match(a1, &"71:00000000000000000001")],
		[type_match(a0, &"72:00000000000000000001"), type_match(a1, &"71:00000000000000000002")],
		[type_match(a0, &"72:00000000000000000002"), type_match(a1, &"72:00000000000000000001")],
		[type_match(a0, &"73:00000000000000000001"), type_match(a1, &"72:00000000000000000002")],
		[type_match(a0, &"73:00000000000000000002"), type_match(a1, &"73:00000000000000000001")],
	])

func directory_open(a0, a1, a2):
	return any([
		given(func(v0, v1, v2, v3): return [type_match(a0, v0), type_match(a1, v1), type_match(a2, v2), directory_until(v0, v3), type_match(math_lt(v1, v3), true), directory_at(v0, v2)]),
	])

func directory_until(a0, a1):
	return any([
		[type_match(a0, 7777), type_match(a1, 2000)],
		[type_match(a0, 7778), type_match(a1, 1000)],
	])

func directory_at(a0, a1):
	return any([
		[type_match(a0, 7777), type_match(a1, &"gate.test:4433")],
		[type_match(a0, 7778), type_match(a1, &"late.test:4433")],
	])

func inventory_may(a0, a1, a2):
	return any([
		given(func(v0, v1): return [type_match(a0, v0), type_match(a1, v1), type_match(a2, &"read"), inventory_owner(v1, v0)]),
		given(func(v0, v1): return [type_match(a0, v0), type_match(a1, v1), type_match(a2, &"take"), inventory_owner(v1, v0)]),
	])

func inventory_owner(a0, a1):
	return any([
		[type_match(a0, &"chair"), type_match(a1, &"ada")],
	])

func msf_may_contain(a0, a1):
	return any([
		[type_match(a0, 70), type_match(a1, 71)],
		[type_match(a0, 70), type_match(a1, 72)],
		[type_match(a0, 70), type_match(a1, 73)],
		[type_match(a0, 71), type_match(a1, 71)],
		[type_match(a0, 71), type_match(a1, 72)],
		[type_match(a0, 72), type_match(a1, 72)],
		[type_match(a0, 72), type_match(a1, 73)],
		[type_match(a0, 73), type_match(a1, 73)],
	])

func solve(q0):
	msf_type_violation(71, &"71:00000000000000000001", 71, 11, 0, q0)
