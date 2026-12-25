# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## The other people the authority sends, each drawn as a body: a VRM whose head and hands are where the packets put
## them (player_feed.gd), with the arms solved and the springs stepped here (avatar.gd), its feet on the floor
## (foot_planting.gd) and a name over it (nameplate.gd). Which avatar a person wears is not on the wire yet, so it is one
## of those this client is given, by the player's number, the same for everybody who is given the same ones; neither is a
## name. A peer with no avatar file, or whose head was never
## tracked, is a marker at each tracked part.
##
## A part that loses tracking goes to where it rests: the head to standing over the root, looking the way the person
## goes, and a hand to their side, swinging against the feet. Somebody far away is sent with no parts at all, and walks
## like that too. A person who comes fades in, and one who has left fades out where they stood; nobody is hidden for
## being far away.
##
## What a person is drawn with goes by how far they are: the whole avatar; from CALMER_METRES the same avatar without
## its springs and posed in every second or third frame; and from FAR_METRES, or when more than AVATARS_MOST people
## are nearer, one instance of a coarse mesh of the same avatar, walking (far_people.gd). Where the avatar's baked file
## and a graphics card are, the crowd draws those instead (crowd_people.gd).

const Avatar := preload("avatar.gd")
const Nameplate := preload("nameplate.gd")
const FarPeople := preload("far_people.gd")
const CrowdPeople := preload("crowd_people.gd")
const PlayerFeed := preload("player_feed.gd")
const Looks := preload("person_looks.gd")
const Packets := preload("player_packets.gd")
const MARKER_SIZE_METRES := 0.18
const MARKED_PARTS := 3
## Of a person with no avatar, where a hand hangs: from the head, over the head's height from the floor, the left one,
## turned as the head faces. An avatar has its own (avatar.gd hand_at_side()).
const HAND_AT_SIDE := Vector3(-0.15, -0.52, -0.03)
const HAND_DOWN_SECONDS := 0.6
const STANDING_HEAD_METRES := 1.5
const HAND_BACK_SECONDS := 0.2
## All the parts come and go together when somebody crosses the distance to which parts are sent.
const REST_SECONDS := 0.2
## How far a hand at rest swings for each metre between the feet.
const SWING_SHARE := 0.45
const TURN_SECONDS := 0.2
const WALKS_METRES_A_SECOND := 0.3
const COMES_SECONDS := 0.3
## As many whole avatars as there ever are, all made before anybody comes: making one takes many frames. Of each of
## several files there are its share of them and SPARE_MORE, and who finds none left of theirs is drawn as from afar.
const AVATARS_MOST := 12
const SPARE_MORE := 2
const FAR_METRES := 36.0
const NEAR_METRES := 30.0
const CALMER_METRES := 9.0
const CALMEST_METRES := 18.0
const SPRINGS_SETTLE_SECONDS := 0.5
const CHANGE_SECONDS := 0.25
const FAR_FRAMES := 4
## Somebody out of the picture is posed this seldom, for their shadow and for the moment they are seen again.
const UNSEEN_FRAMES := 4
const UNSEEN_METRES := 3.0
const RANKED_SECONDS := 0.25
const LEAVES_SECONDS := 0.3


## One of the avatars that are worn here.
class Look extends RefCounted:
	var path := ""
	var spare: Array[Node3D] = []
	var far: MultiMeshInstance3D # the drawing of its wearers who are far away, or null when none can be made of it
	var standing := STANDING_HEAD_METRES
	var hand_at_side := HAND_AT_SIDE


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := false


class Body extends Node3D:
	var player := 0
	var look: Look
	var avatar: Node3D
	var nameplate: Label3D
	## Where the person stands, as drawn.
	var root_place := Vector3.ZERO
	## The head, the left hand and the right hand as the packets have them now.
	var parts: Array[Part] = [Part.new(), Part.new(), Part.new()]
	## The same as they are drawn: a lost one stays with the body.
	var shown: Array[Part] = [Part.new(), Part.new(), Part.new()]
	var markers: Array[MeshInstance3D] = []
	var share := 0.0 # how much of the person is faded in
	var near := 1.0 # how much of that is the avatar; the rest is the far mesh
	var slot := -1 # in the far mesh's drawing
	var metres := 0.0
	var ranked_near := true
	var waited := 0.0 # since it was last posed
	var shown_tick := -1.0 # the people's tick, with its fraction, that root_place is of
	## The way the person faces, about +Y, 0 being -Z; how far through a stride they are; how much they walk.
	var heading := 0.0
	var phase := 0.0
	var walk := 0.0
	var standing := STANDING_HEAD_METRES
	var measured := false # standing is the person's own, from their tracked head
	var _head_from := Transform3D.IDENTITY # over the root
	var _head_seconds := REST_SECONDS
	var _head_was_tracked := false
	var _last_root := Vector3.ZERO
	var _walked := {} # the root and the head as the packets have them -> [where that was, how far corrections had moved it]
	var _head_last := Vector3.ZERO
	var settled_root := Vector3.ZERO # the root that the shown parts are about
	var _faded := -1.0
	## For each hand: where it was about the body when it was lost or found, and how long ago that was.
	var _hand_from: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
	var _hand_seconds: Array[float] = [HAND_DOWN_SECONDS, HAND_DOWN_SECONDS]
	var _hand_was_tracked: Array[bool] = [false, false]
	var _hand_was_walked: Array[bool] = [false, false] # it hung as the legs' recorded walk has it
	var _meshes: Array = []

	func foot_places() -> Array:
		return [] if avatar == null or avatar.legs == null else avatar.legs.feet.map(func(p_foot: Variant) -> Vector3: return p_foot.place)

	func is_coming_back(p_arm: int) -> bool:
		return _hand_was_tracked[p_arm] and _hand_seconds[p_arm] < _back_seconds()

	func _back_seconds() -> float:
		return HAND_BACK_SECONDS if _head_seconds >= REST_SECONDS else REST_SECONDS

	## Follows the root: which way the person goes and how fast.
	func walks(p_delta: float, p_stride_metres: float) -> void:
		var gone := Vector2(root_place.x - _last_root.x, root_place.z - _last_root.z)
		_last_root = root_place
		if p_delta <= 0.0 or not gone.is_finite() or gone.length() > 2.0:
			return
		var speed := gone.length() / p_delta
		walk = lerpf(walk, smoothstep(0.1, 0.9, speed), 1.0 - exp(-p_delta / TURN_SECONDS))
		phase = fposmod(phase + gone.length() / (p_stride_metres * clampf(sqrt(speed / 1.2), 0.6, 1.8)), 1.0)
		if parts[0].valid:
			heading = shown[0].pose.basis.get_euler().y
		elif speed > WALKS_METRES_A_SECOND:
			heading = lerp_angle(heading, atan2(-gone.x, -gone.y), 1.0 - exp(-p_delta / TURN_SECONDS))

	## The place of the body that its hands are kept about: under the head's own place, turned as it faces.
	func _about() -> Transform3D:
		return Transform3D(Basis(Vector3.UP, shown[0].pose.basis.get_euler().y), shown[0].pose.origin)

	func settle(p_delta: float) -> void:
		var tracked_head := parts[0].valid
		if tracked_head:
			standing = maxf(standing, parts[0].pose.origin.y - root_place.y) if measured else parts[0].pose.origin.y - root_place.y
			measured = true
		if tracked_head != _head_was_tracked:
			_head_was_tracked = tracked_head
			_head_seconds = 0.0 if shown[0].valid else REST_SECONDS
			_head_from = Transform3D(shown[0].pose.basis, shown[0].pose.origin - settled_root)
		_head_seconds += p_delta
		var rest := Transform3D(Basis(Vector3.UP, heading), Vector3.UP * standing)
		var head := Transform3D(parts[0].pose.basis, parts[0].pose.origin - root_place) if tracked_head else rest
		if _head_seconds < REST_SECONDS:
			head = _head_from.orthonormalized().interpolate_with(head.orthonormalized(), smoothstep(0.0, 1.0, _head_seconds / REST_SECONDS))
		shown[0].pose = Transform3D(head.basis, head.origin + root_place)
		shown[0].valid = true
		settled_root = root_place
		var about := _about()
		var stepped := 0.0 # how far the left foot is ahead of the right one
		var feet := foot_places()
		if feet.size() == 2:
			stepped = (feet[0] - feet[1]).dot(-about.basis.z)
		var height := maxf(shown[0].pose.origin.y - root_place.y, 0.3)
		for arm in 2:
			var tracked := parts[arm + 1].valid
			# Legs that go by a recorded walk may know where that walk has the hands.
			var walked: Variant = null
			if not tracked and avatar != null and avatar.legs != null and avatar.legs.has_method(&"hand_of_walk"):
				walked = avatar.legs.call(&"hand_of_walk", arm)
				if walked != null:
					# The legs say it about the body, whose place is this frame's and not the one they last stepped in.
					var stands := Transform3D(Basis(Vector3.UP, avatar.frame.facing), Vector3(shown[0].pose.origin.x, root_place.y, shown[0].pose.origin.z))
					walked = stands * (walked as Transform3D)
			if tracked != _hand_was_tracked[arm] or (walked != null) != _hand_was_walked[arm]:
				_hand_was_tracked[arm] = tracked
				_hand_was_walked[arm] = walked != null
				_hand_seconds[arm] = 0.0 if shown[arm + 1].valid else HAND_DOWN_SECONDS
			_hand_seconds[arm] += p_delta
			var side := Vector3(-1.0 if arm == 1 else 1.0, 1.0, 1.0)
			var down := Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), look.hand_at_side * side * height - Vector3(0.0, 0.0, stepped * SWING_SHARE * (-1.0 if arm == 0 else 1.0)))
			var toward := parts[arm + 1].pose if tracked else about * down if walked == null else walked as Transform3D
			var along := smoothstep(0.0, 1.0, _hand_seconds[arm] / (_back_seconds() if tracked else HAND_DOWN_SECONDS))
			if along >= 1.0 or not shown[arm + 1].valid:
				shown[arm + 1].pose = toward
			else:
				if _hand_seconds[arm] <= p_delta:
					_hand_from[arm] = _last_about.affine_inverse() * shown[arm + 1].pose
				shown[arm + 1].pose = (about * _hand_from[arm]).orthonormalized().interpolate_with(toward.orthonormalized(), along)
			shown[arm + 1].valid = true
		_last_about = about

	var _last_about := Transform3D.IDENTITY

	## How far the drawn head went since this was last asked, but for what the person walked: corrections, and the way
	## between a tracked head and the calm pose. Each of p_leads is [where it is, how far corrections have moved it] of the
	## root and of the head, if that is tracked. The person walks as their head does, once it was tracked before too.
	func unwalked(p_leads: Dictionary) -> Vector3:
		var head := shown[0].pose.origin
		var way := head - _head_last
		_head_last = head
		var by := 1 if p_leads.has(1) and _walked.has(1) else PlayerFeed.ROOT
		if _walked.has(by):
			way -= (p_leads[by][0] - _walked[by][0]) - (p_leads[by][1] - _walked[by][1])
		else:
			way = Vector3.ZERO
		_walked = p_leads
		return way

	func fade(p_share: float) -> void:
		share = clampf(p_share, 0.0, 1.0)
		if avatar == null or _faded == share * near:
			return
		_faded = share * near
		if _meshes.is_empty():
			_meshes = avatar.find_children("*", "GeometryInstance3D", true, false)
		for mesh: GeometryInstance3D in _meshes:
			mesh.transparency = 1.0 - _faded

	func wear(p_avatar: Node3D) -> void:
		avatar = p_avatar
		if avatar != null and avatar.legs != null and &"number" in avatar.legs:
			avatar.legs.number = player # every viewer's legs take this person's steps at the same moments
		_meshes = []
		_faded = -1.0
		if avatar != null:
			_meshes = avatar.find_children("*", "GeometryInstance3D", true, false)
			Looks.wear(_meshes, player)


## The .vrm files that peers wear, by commas, or "none".
var avatar_path := "none"
## The baked files of the same avatars, by commas, or "none".
var crowd_files := "none"
## Who draws the far ones, or null when far_people.gd does. For a check, the node it is to draw with.
var crowd: CrowdPeople
var crowd_node: Node3D
var _looks: Array[Look] = []
## player -> Body
var bodies := {}
## Those who have left and are still fading.
var leaving: Array[Body] = []
## A control: a player that is not drawn.
var left_out := 0
var _marker_mesh := BoxMesh.new()
var _frame := 0
var _ranked_seconds := RANKED_SECONDS


func _init() -> void:
	name = "Peers"
	_marker_mesh.size = Vector3.ONE * MARKER_SIZE_METRES


## What is shown for a player's name. The wire carries none, so it is a guest with a short number, the same for
## everybody who sees them. The number is drawn from the player's and is not the player's: an id is nobody's to read.
static func name_of(p_player: int) -> String:
	return "Guest %d" % (100 + ((p_player * 2654435761) & 0xffffffff) / 65536 % 900)


## Reads the avatars' files, and makes the first few bodies, before anybody comes.
func prepare() -> void:
	if not _looks.is_empty():
		return
	var paths := avatar_path.split(",", false)
	for path in paths:
		var look := Look.new()
		look.path = path
		_looks.append(look)
		if path == "none":
			continue
		Avatar.keep_model(path)
		var model := Avatar.kept(path)
		if model != null:
			add_child(model)
			look.far = FarPeople.new()
			if look.far.make(model):
				add_child(look.far)
				look.standing = look.far.head_height
			else:
				look.far.free()
				look.far = null
			model.free()
		while look.spare.size() < mini(AVATARS_MOST, ceili(float(AVATARS_MOST) / paths.size()) + SPARE_MORE):
			var avatar := _new_avatar(look)
			if avatar == null:
				break
			look.spare.append(avatar)
	if _looks.all(func(p_look: Look) -> bool: return p_look.far != null):
		crowd = CrowdPeople.new()
		crowd.kind_of = func(p_player: int) -> int: return _looks.find(_look_of(p_player))
		if not crowd.start(self, crowd_files, crowd_node):
			crowd = null


## What p_player wears: everybody who has the same files sees the same.
func _look_of(p_player: int) -> Look:
	if _looks.is_empty():
		prepare()
	var look := _looks[((p_player * 2654435761) & 0xffffffff) / 65536 % _looks.size()]
	return look if look.far != null or not look.spare.is_empty() else _looks[0]


func _new_avatar(p_look: Look) -> Node3D:
	var avatar := Avatar.new()
	add_child(avatar)
	if not avatar.setup(p_look.path, Avatar.HEAD_WHOLE, true):
		avatar.queue_free()
		return null
	p_look.hand_at_side = avatar.hand_at_side()
	# A peer's hand is drawn where it is, so that it meets what it touches: it is not carried over to the length of the
	# avatar's own arm.
	avatar.calibrate_arms = false
	# Stood up once, so that what is made at first sight of a person is made already.
	var standing: Array[Part] = [Part.new(), Part.new(), Part.new()]
	for index in MARKED_PARTS:
		standing[index].valid = true
		standing[index].pose.origin = Vector3.UP * p_look.standing + [Vector3.ZERO, p_look.hand_at_side,
				p_look.hand_at_side * Vector3(-1.0, 1.0, 1.0)][index] * p_look.standing
	avatar.follow(standing, 0.0, 0.0)
	avatar.renew()
	_set_drawn(avatar, false)
	return avatar


## An avatar nobody wears is not posed either.
static func _set_drawn(p_avatar: Node3D, p_drawn: bool) -> void:
	p_avatar.visible = p_drawn
	p_avatar.process_mode = Node.PROCESS_MODE_INHERIT if p_drawn else Node.PROCESS_MODE_DISABLED


func _put_away(p_body: Body) -> void:
	_take_avatar(p_body)
	_leave_far(p_body)
	p_body.queue_free()


func _take_avatar(p_body: Body) -> void:
	if p_body.avatar == null:
		return
	p_body.near = 1.0
	p_body.fade(1.0)
	_set_drawn(p_body.avatar, false)
	_set_posed_by_hand(p_body.avatar, false)
	p_body.avatar.renew()
	p_body.look.spare.append(p_body.avatar)
	p_body.wear(null)


func _leave_far(p_body: Body) -> void:
	if p_body.slot >= 0:
		p_body.look.far.give_back(p_body.slot)
		p_body.slot = -1


## Whether p_player is drawn as a person, in either way.
func is_drawn(p_player: int) -> bool:
	var body: Body = bodies.get(p_player)
	if body == null:
		return crowd != null and crowd.crowd.is_drawn(p_player)
	return (body.slot >= 0 or crowd != null and crowd.crowd.is_drawn(p_player) or body.avatar != null and body.avatar.visible) and body.share > 0.0


## Posed by hand, the skeleton keeps its pose until it is told how long has passed.
static func _set_posed_by_hand(p_avatar: Node3D, p_by_hand: bool) -> void:
	p_avatar.skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL if p_by_hand \
			else Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE


## Draws everybody in p_feed but p_self at p_now_usec, as p_viewer sees them.
func draw(p_feed: RefCounted, p_self: int, p_now_usec: int, p_viewer: Camera3D = null, p_delta := 0.0) -> void:
	var people: RefCounted = p_feed.players
	var seen_from := p_viewer != null and p_viewer.is_inside_tree()
	var eyes := p_viewer.global_position if seen_from else Vector3.ZERO
	_frame += 1
	if crowd != null:
		crowd.take_news(people, bodies, p_self, left_out, eyes, FAR_METRES)
	for player: int in bodies.keys() if crowd == null else people.went.keys() + [p_self]:
		if people.players.has(player) and player != p_self:
			continue
		if crowd != null:
			crowd.leave(player)
		if bodies.has(player):
			leaving.append(bodies[player])
			bodies.erase(player)
	people.went.clear()
	for body: Body in leaving.duplicate():
		body.fade(body.share - p_delta / LEAVES_SECONDS)
		body.nameplate.place(body.shown[0].pose.origin, eyes, body.share)
		if body.slot >= 0:
			_put_far(body)
		if body.share <= 0.0 or p_delta <= 0.0:
			leaving.erase(body)
			_put_away(body)
	for player: int in people.players if crowd == null else crowd.busy.keys():
		if player == p_self or player == left_out or not people.players.has(player):
			continue
		var body: Body = bodies.get(player)
		if body != null:
			body.waited += p_delta
			# Told apart by their number, the far ones are not all moved in one frame.
			if body.avatar == null and body.look.far != null and body.near <= 0.0 and body.share >= 1.0 and (_frame + player) % FAR_FRAMES != 0 \
					and not body.ranked_near and people.presence(player) >= 1.0 and (crowd == null or body.metres > CALMER_METRES and not crowd.due.has(player)):
				continue
		var root: Variant = people.drawn(p_feed, player, PlayerFeed.ROOT, p_now_usec)
		if root == null:
			continue
		if body == null:
			body = _returned(player)
			bodies[player] = body
			body.root_place = (root as Transform3D).origin
			body._last_root = body.root_place
			body.waited = p_delta
			body.metres = eyes.distance_to(body.root_place)
			body.ranked_near = body.metres < NEAR_METRES or not seen_from
			if body.avatar == null and body.slot < 0:
				body.near = 1.0 if body.ranked_near and not body.look.spare.is_empty() else 0.0
		_draw_one(people, p_feed, body, (root as Transform3D).origin, p_now_usec, p_viewer if seen_from else null, eyes, p_delta)
	_ranked_seconds += p_delta
	if _ranked_seconds >= RANKED_SECONDS:
		_ranked_seconds = 0.0
		_rank()
	for look in _looks:
		if look.far != null:
			look.far.show_all()
	if crowd != null:
		crowd.step(people, bodies, p_viewer if seen_from else null, p_now_usec, p_delta, FAR_METRES)


func _draw_one(p_people: RefCounted, p_feed: RefCounted, p_body: Body, p_root: Vector3, p_now_usec: int, p_viewer: Camera3D,
		p_eyes: Vector3, p_delta: float) -> void:
	var moved := p_root - p_body.root_place
	p_body.root_place = p_root
	p_body.shown_tick = p_people.shown_tick(p_feed, p_body.player, p_now_usec)
	p_body.metres = p_eyes.distance_to(p_root)
	var share := minf(1.0 if p_delta <= 0.0 else p_body.share + p_body.waited / COMES_SECONDS, p_people.presence(p_body.player))
	var far := p_body.look.far
	var spare := p_body.look.spare
	# From one drawing to the other only when both can be there.
	var toward := 1.0 if far == null or p_body.ranked_near and (p_body.avatar != null or not spare.is_empty()) else 0.0
	if toward > 0.0 and p_body.avatar == null and not spare.is_empty():
		p_body.wear(spare.pop_back())
	if far != null:
		p_body.near = toward if p_delta <= 0.0 else move_toward(p_body.near, toward, p_delta / CHANGE_SECONDS)
	p_body.fade(share)
	if p_body.near <= 0.0:
		_take_avatar(p_body)
		p_body.near = 0.0
	var worn := p_body.avatar != null
	var every := 1
	if worn and p_viewer != null and p_body.shown[0].valid and p_delta > 0.0 and p_body.near >= 1.0:
		every = 1 if p_body.metres < CALMER_METRES else 2 if p_body.metres < CALMEST_METRES else 3
		if p_body.metres > UNSEEN_METRES and not p_viewer.is_position_in_frustum(p_root + Vector3.UP):
			every = maxi(every, UNSEEN_FRAMES)
	if every > 1 and (_frame + p_body.player) % every != 0:
		# Between two poses the body still goes with the person, in every frame.
		p_body.avatar.model.global_position += moved
		p_body.shown[0].pose.origin += moved
		p_body.settled_root = p_root
		p_body.nameplate.place(p_body.shown[0].pose.origin, p_eyes, p_body.share)
		return
	for index in MARKED_PARTS:
		var pose: Variant = p_people.drawn(p_feed, p_body.player, index + 1, p_now_usec)
		p_body.parts[index].valid = pose != null
		if pose != null:
			p_body.parts[index].pose = pose
	var was_measured := p_body.measured
	p_body.walks(p_body.waited, far.stride_metres * _far_scale(p_body) if far != null else 1.0)
	p_body.settle(p_body.waited)
	if worn:
		if p_body.measured and not was_measured:
			p_body.avatar.renew() # it was sized to nobody in particular until their head was tracked
		if not p_body.avatar.visible:
			_set_drawn(p_body.avatar, true)
		var springs: SkeletonModifier3D = p_body.avatar.springs
		if springs != null:
			springs.influence = move_toward(springs.influence, 1.0 if p_body.metres < CALMER_METRES else 0.0, p_body.waited / SPRINGS_SETTLE_SECONDS)
			if springs.active != (springs.influence > 0.0):
				springs.active = springs.influence > 0.0
		p_body.avatar.viewer_metres = p_body.metres
		var leads := { PlayerFeed.ROOT: [p_body.root_place, p_people.shifted(p_body.player, PlayerFeed.ROOT)] }
		if p_body.parts[0].valid:
			leads[1] = [p_body.parts[0].pose.origin, p_people.shifted(p_body.player, 1)]
		p_body.avatar.shifted = p_body.unwalked(leads)
		p_body.avatar.hands_at_rest = [not p_body.parts[1].valid, not p_body.parts[2].valid]
		p_body.avatar.frame.moment = p_body.shown_tick / Packets.TICK_HZ if p_body.shown_tick >= 0.0 else -1.0
		p_body.avatar.follow(p_body.shown, p_body.root_place.y, p_body.waited)
		_set_posed_by_hand(p_body.avatar, every > 1)
		if every > 1:
			p_body.avatar.skeleton.advance(p_body.waited)
	if crowd != null and crowd.draw(p_people, p_body, worn and toward > 0.0, _far_scale(p_body), p_now_usec):
		_leave_far(p_body)
	elif p_body.near < 1.0 and far != null:
		if p_body.slot < 0:
			p_body.slot = far.take_slot(p_body.player)
		_put_far(p_body)
	else:
		_leave_far(p_body)
	p_body.waited = 0.0
	for index in MARKED_PARTS:
		p_body.markers[index].visible = p_body.parts[index].valid and not worn and far == null
		p_body.markers[index].transform = p_body.parts[index].pose
	p_body.nameplate.place(p_body.shown[0].pose.origin, p_eyes, p_body.share)


func _far_scale(p_body: Body) -> float:
	return clampf(p_body.standing / p_body.look.far.head_height, 0.25, 4.0)


func _put_far(p_body: Body) -> void:
	p_body.look.far.put(p_body.slot, p_body.root_place, p_body.heading, _far_scale(p_body), p_body.phase, p_body.walk, p_body.share * (1.0 - p_body.near))


## Who is near enough for an avatar: the nearest AVATARS_MOST, and nobody goes back and forth at the edge.
func _rank() -> void:
	var by_distance: Array = []
	for player: int in bodies if crowd == null else crowd.busy.keys() + crowd.about.keys():
		var body: Body = bodies.get(player)
		if body != null and (body.ranked_near or body.metres < FAR_METRES):
			by_distance.append([body.metres * (NEAR_METRES / FAR_METRES if body.ranked_near else 1.0), player])
	by_distance.sort()
	for index in by_distance.size():
		var body: Body = bodies[by_distance[index][1]]
		body.ranked_near = index < AVATARS_MOST and by_distance[index][0] < NEAR_METRES
		if crowd != null and body.ranked_near:
			crowd.wake(body, body.player)


## Somebody who comes back while they still fade out is that body, and nobody is drawn twice.
func _returned(p_player: int) -> Body:
	for body: Body in leaving:
		if body.player == p_player:
			leaving.erase(body)
			return body
	return _new_body(p_player)


func _new_body(p_player: int) -> Body:
	var body := Body.new()
	body.name = "Peer_%d" % p_player
	body.player = p_player
	body.look = _look_of(p_player)
	body.standing = body.look.standing
	if crowd != null:
		body.heading = crowd.way_of(p_player)
	add_child(body)
	body.nameplate = Nameplate.new()
	body.nameplate.text = name_of(p_player)
	body.add_child(body.nameplate)
	for index in MARKED_PARTS:
		var marker := MeshInstance3D.new()
		marker.mesh = _marker_mesh
		marker.visible = false
		body.add_child(marker)
		body.markers.append(marker)
	if body.look.path not in ["", "none"] and body.look.far == null:
		body.wear(_new_avatar(body.look) if body.look.spare.is_empty() else body.look.spare.pop_back())
	return body
