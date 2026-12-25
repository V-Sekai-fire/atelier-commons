/*
 * make_motions.cpp
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 */
// make_motions body.mjb muscle_motions.bin CLIP_DIRECTORY...           [first argument --exchange: a control]
// Puts the clips of interactor-motion-matching-guest (skeleton.txt, parents.txt, transforms.f32) on the skeleton of the
// muscles, a hundred frames a second.
//
// The table below says which joint of the clips is which bone of the model. It was made for this file from the two
// skeletons alone: a limb's joints by what their names say (LeftShin turns at the knee, and so does tibia_l), and the
// trunk by place: Neck1 and head_neck are both where the neck begins, and Chest goes with the vertebra that is as far up
// from the hips to that point, which is looked up here and printed. No table of any other body model was used.
//
// For each frame the bones' directions are taken from the clip and their lengths from the model, and the joints' angles
// are those that bring the model's points nearest to that, inside the joints' ranges. The angles are then smoothed, both
// ways, so that nothing is late.
#include <mujoco/mujoco.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <sstream>
#include <string>
#include <vector>

namespace {

constexpr double TICK_SECONDS = 0.01;
constexpr double PI = 3.14159265358979323846;
constexpr double WALK_HERTZ = 6.0, RUN_HERTZ = 10.0; // what is quicker than this is smoothed away
constexpr double SKULL_METRES = 0.1; // a point of the head over the neck, for the way the head is turned
constexpr int STEPS = 12;
constexpr double KEPT = 0.02; // metres for a radian: a joint that no point tells of stays as it was
constexpr double EASY = 0.004; // and slowly goes back to the model's own stand
// A leg's points off the clip's, in metres; written before the first run.
constexpr double LEGS_MEAN = 0.03, LEGS_MOST = 0.06; // mean, and 99 of 100

struct Pair {
	const char* joint; // of the clip
	const char* bone; // of the model
	const char* from; // the joint it hangs from here
	double weight;
};
const Pair PAIRS[] = {
	{ "LeftLeg", "femur_l", "", 1.0 },
	{ "RightLeg", "femur_r", "", 1.0 },
	{ "LeftShin", "tibia_l", "LeftLeg", 1.0 },
	{ "RightShin", "tibia_r", "RightLeg", 1.0 },
	{ "LeftFoot", "talus_l", "LeftShin", 1.0 },
	{ "RightFoot", "talus_r", "RightShin", 1.0 },
	{ "LeftToeBase", "toes_l", "LeftFoot", 1.0 },
	{ "RightToeBase", "toes_r", "RightFoot", 1.0 },
	{ "Chest", "", "", 0.5 }, // by place
	{ "Neck1", "head_neck", "Chest", 0.7 },
	{ "Head", "head_neck", "Neck1", 0.5 }, // SKULL_METRES over it
	{ "LeftArm", "humerus_l", "Neck1", 0.4 },
	{ "RightArm", "humerus_r", "Neck1", 0.4 },
	{ "LeftForeArm", "ulna_l", "LeftArm", 0.4 },
	{ "RightForeArm", "ulna_r", "RightArm", 0.4 },
	{ "LeftHand", "hand_l", "LeftForeArm", 0.4 },
	{ "RightHand", "hand_r", "RightForeArm", 0.4 },
};
constexpr int POINTS = sizeof(PAIRS) / sizeof(PAIRS[0]);
constexpr int LEG_POINTS = 8, CHEST = 8, NECK = 9, SKULL = 10;

std::string read_text(const std::filesystem::path& path) {
	std::ifstream file(path, std::ios::binary);
	return { std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>() };
}

struct Clip {
	std::string name;
	int frames = 0;
	double rate = 60.0;
	std::vector<double> points; // a frame: the clip's joints of PAIRS, in the model's axes
	std::vector<double> hips; // a frame: the middle of its two hip joints
	bool read(const std::filesystem::path& directory);
};

bool Clip::read(const std::filesystem::path& directory) {
	std::istringstream skeleton(read_text(directory / "skeleton.txt")), parents_text(read_text(directory / "parents.txt"));
	const std::string bytes = read_text(directory / "transforms.f32");
	std::vector<std::string> names;
	std::vector<int> parents;
	size_t joints = 0;
	for (std::string line; std::getline(skeleton, line);) {
		if (joints > 0 && names.size() < joints) {
			names.push_back(line);
		} else {
			std::sscanf(line.c_str(), "frames %d fps %lf joints %zu", &frames, &rate, &joints);
		}
	}
	for (int parent = 0; parents_text >> parent;) {
		parents.push_back(parent);
	}
	if (joints == 0 || names.size() != joints || parents.size() != joints || bytes.size() != static_cast<size_t>(frames) * joints * 48) {
		return false;
	}
	int source[POINTS];
	for (int point = 0; point < POINTS; point++) {
		const std::vector<std::string>::iterator found = std::find(names.begin(), names.end(), PAIRS[point].joint);
		if (found == names.end()) {
			return false;
		}
		source[point] = static_cast<int>(found - names.begin());
	}
	name = directory.filename().string();
	std::vector<float> local(joints * 12);
	std::vector<double> turn(joints * 9), place(joints * 3);
	for (int frame = 0; frame < frames; frame++) {
		std::memcpy(local.data(), bytes.data() + static_cast<size_t>(frame) * joints * 48, joints * 48);
		for (size_t joint = 0; joint < joints; joint++) {
			double own[9], at[3];
			for (int index = 0; index < 9; index++) {
				own[index] = local[joint * 12 + index];
			}
			for (int axis = 0; axis < 3; axis++) {
				at[axis] = local[joint * 12 + 9 + axis];
			}
			if (parents[joint] < 0) {
				mju_copy(&turn[joint * 9], own, 9);
				mju_copy3(&place[joint * 3], at);
			} else {
				const double* parent = &turn[static_cast<size_t>(parents[joint]) * 9];
				mju_mulMatMat(&turn[joint * 9], parent, own, 3, 3, 3);
				mju_mulMatVec3(&place[joint * 3], parent, at);
				mju_addTo3(&place[joint * 3], &place[static_cast<size_t>(parents[joint]) * 3]);
			}
		}
		// The clips have x to the left, y up and z ahead; the model x ahead, y to the left and z up.
		for (int point = 0; point < POINTS; point++) {
			const double* at = &place[static_cast<size_t>(source[point]) * 3];
			points.insert(points.end(), { at[2], at[0], at[1] });
		}
		const double* own = &points[static_cast<size_t>(frame) * POINTS * 3];
		for (int axis = 0; axis < 3; axis++) {
			hips.push_back(0.5 * (own[axis] + own[3 + axis]));
		}
	}
	return frames >= 2;
}

struct Body {
	mjModel* model = nullptr;
	mjData* data = nullptr;
	std::vector<int> leader, column; // of a dof: whom it follows, and its place among those that lead
	std::vector<double> ratio;
	int columns = 0;
	int bone[POINTS] = {};
	double skull[3] = {}; // in the neck's bone
	int from[POINTS] = {};
	double length[POINTS] = {}; // to the point it hangs from; for the hips from their middle
	double leg = 0.0;

	bool load(const char* path);
	void follow();
	void points(double* out) const;
	double lowest() const;
};

// Joints that the model ties to others have the place that belongs to those.
void Body::follow() {
	for (int equality = 0; equality < model->neq; equality++) {
		const int own = model->eq_obj1id[equality], other = model->eq_obj2id[equality];
		const double* c = model->eq_data + mjNEQDATA * equality;
		const double at = data->qpos[model->jnt_qposadr[other]] - model->qpos0[model->jnt_qposadr[other]];
		data->qpos[model->jnt_qposadr[own]] = model->qpos0[model->jnt_qposadr[own]] + c[0] + at * (c[1] + at * (c[2] + at * (c[3] + at * c[4])));
		ratio[model->jnt_dofadr[own]] = c[1] + at * (2.0 * c[2] + at * (3.0 * c[3] + at * 4.0 * c[4]));
	}
	mju_normalize4(data->qpos + 3);
	mj_kinematics(model, data);
	mj_comPos(model, data);
}

void Body::points(double* out) const {
	for (int point = 0; point < POINTS; point++) {
		mju_copy3(out + 3 * point, data->xpos + 3 * bone[point]);
	}
	double over[3];
	mju_mulMatVec3(over, data->xmat + 9 * bone[SKULL], skull);
	mju_addTo3(out + 3 * SKULL, over);
}

double Body::lowest() const {
	double sole = 1e9;
	for (int geom = 0; geom < model->ngeom; geom++) {
		if (model->geom_type[geom] == mjGEOM_CAPSULE && model->geom_contype[geom] != 0) {
			const double half = model->geom_size[3 * geom + 1] * std::fabs(data->geom_xmat[9 * geom + 8]);
			sole = std::min(sole, data->geom_xpos[3 * geom + 2] - half - model->geom_size[3 * geom]);
		}
	}
	return sole;
}

bool Body::load(const char* path) {
	model = mj_loadModel(path, nullptr);
	if (model == nullptr) {
		return false;
	}
	data = mj_makeData(model);
	leader.resize(model->nv);
	column.assign(model->nv, 0);
	ratio.assign(model->nv, 1.0);
	for (int dof = 0; dof < model->nv; dof++) {
		leader[dof] = dof;
	}
	for (int equality = 0; equality < model->neq; equality++) {
		if (model->eq_type[equality] != mjEQ_JOINT || model->eq_obj2id[equality] < 0) {
			return false;
		}
		const int dof = model->jnt_dofadr[model->eq_obj1id[equality]];
		leader[dof] = model->jnt_dofadr[model->eq_obj2id[equality]];
		column[dof] = -1;
	}
	for (int dof = 0; dof < model->nv; dof++) {
		if (column[dof] >= 0) {
			column[dof] = columns++;
		}
	}
	follow();
	for (int point = 0; point < POINTS; point++) {
		bone[point] = PAIRS[point].bone[0] == '\0' ? 0 : mj_name2id(model, mjOBJ_BODY, PAIRS[point].bone);
		from[point] = -1;
		for (int other = 0; other < POINTS; other++) {
			if (std::strcmp(PAIRS[point].from, PAIRS[other].joint) == 0) {
				from[point] = other;
			}
		}
		if (bone[point] < 0) {
			std::printf("the model has no %s\n", PAIRS[point].bone);
			return false;
		}
	}
	const double up[3] = { 0.0, 0.0, SKULL_METRES };
	mju_mulMatTVec3(skull, data->xmat + 9 * bone[SKULL], up);
	return true;
}

// The vertebra that is as far up from the hips to the neck as the clip's Chest is.
void place_chest(Body& body, const Clip& clip) {
	const double* own = clip.points.data();
	const double chest = own[3 * CHEST + 2] - clip.hips[2], neck = own[3 * NECK + 2] - clip.hips[2];
	const double hips = 0.5 * (body.data->xpos[3 * body.bone[0] + 2] + body.data->xpos[3 * body.bone[1] + 2]);
	const double all = body.data->xpos[3 * body.bone[NECK] + 2] - hips;
	double nearest = 1e9;
	for (int bone = body.model->body_parentid[body.bone[NECK]]; bone > 0; bone = body.model->body_parentid[bone]) {
		const double off = std::fabs((body.data->xpos[3 * bone + 2] - hips) / all - chest / neck);
		if (off < nearest) {
			nearest = off;
			body.bone[CHEST] = bone;
		}
	}
	std::printf("Chest, %.2f of the way from the hips to the neck, goes with %s, %.2f off\n", chest / neck,
		mj_id2name(body.model, mjOBJ_BODY, body.bone[CHEST]), nearest);
	double at[POINTS * 3];
	body.points(at);
	for (int point = 0; point < POINTS; point++) {
		double root[3];
		for (int axis = 0; axis < 3; axis++) {
			root[axis] = 0.5 * (at[axis] + at[3 + axis]);
		}
		body.length[point] = mju_dist3(at + 3 * point, body.from[point] < 0 ? root : at + 3 * body.from[point]);
	}
	body.leg = body.length[2] + body.length[4];
}

// The clip's directions with the model's lengths.
void targets(const Body& body, const Clip& clip, int frame, double* out) {
	const double* own = &clip.points[static_cast<size_t>(frame) * POINTS * 3];
	const double* hips = &clip.hips[static_cast<size_t>(frame) * 3];
	const double leg = mju_dist3(own, own + 6) + mju_dist3(own + 6, own + 12);
	double root[3];
	mju_scl3(root, hips, body.leg / leg);
	for (int point = 0; point < POINTS; point++) {
		const int from = body.from[point];
		double way[3];
		mju_sub3(way, own + 3 * point, from < 0 ? hips : own + 3 * from);
		mju_normalize3(way);
		mju_addScl3(out + 3 * point, from < 0 ? root : out + 3 * from, way, body.length[point]);
	}
}

// Gauss and Newton's steps from where the body is.
void solve(Body& body, const double* wanted, const std::vector<double>& before, int steps) {
	const mjModel* model = body.model;
	mjData* data = body.data;
	const int columns = body.columns;
	std::vector<double> hessian(static_cast<size_t>(columns) * columns), slope(columns), jacobian(3 * static_cast<size_t>(model->nv)),
		row(static_cast<size_t>(columns) * 3), change(columns), difference(model->nv), rest(model->nv), full(model->nv);
	std::vector<char> held(columns);
	for (int step = 0; step < steps; step++) {
		body.follow();
		double at[POINTS * 3];
		body.points(at);
		std::fill(hessian.begin(), hessian.end(), 0.0);
		std::fill(slope.begin(), slope.end(), 0.0);
		for (int point = 0; point < POINTS; point++) {
			mj_jac(model, data, jacobian.data(), nullptr, at + 3 * point, body.bone[point]);
			std::fill(row.begin(), row.end(), 0.0);
			for (int dof = 0; dof < model->nv; dof++) {
				const int to = body.column[body.leader[dof]];
				for (int axis = 0; axis < 3; axis++) {
					row[to * 3 + axis] += body.ratio[dof] * jacobian[axis * model->nv + dof];
				}
			}
			const double weight = PAIRS[point].weight * PAIRS[point].weight;
			for (int first = 0; first < columns; first++) {
				for (int axis = 0; axis < 3; axis++) {
					slope[first] += weight * row[first * 3 + axis] * (wanted[3 * point + axis] - at[3 * point + axis]);
				}
				for (int second = 0; second <= first; second++) {
					hessian[static_cast<size_t>(first) * columns + second] += weight * mju_dot3(&row[first * 3], &row[second * 3]);
				}
			}
		}
		mj_differentiatePos(model, difference.data(), 1.0, data->qpos, before.data());
		mj_differentiatePos(model, rest.data(), 1.0, data->qpos, model->qpos0);
		std::fill(held.begin(), held.end(), 0);
		for (int joint = 0; joint < model->njnt; joint++) {
			const int dof = model->jnt_dofadr[joint];
			const int own = body.column[dof];
			if (own < 0) {
				continue;
			}
			const int count = model->jnt_type[joint] == mjJNT_FREE ? 6 : 1;
			for (int part = 0; part < count; part++) {
				double& diagonal = hessian[static_cast<size_t>(own + part) * columns + own + part];
				diagonal += 1e-8;
				if (count == 1) {
					diagonal += KEPT * KEPT + EASY * EASY;
					slope[own] += KEPT * KEPT * difference[dof] + EASY * EASY * rest[dof];
				}
			}
			// A joint at its end is not turned farther.
			const double place = data->qpos[model->jnt_qposadr[joint]];
			const double* range = model->jnt_range + 2 * joint;
			if (count == 1 && model->jnt_limited[joint] &&
				((place <= range[0] + 1e-9 && slope[own] < 0.0) || (place >= range[1] - 1e-9 && slope[own] > 0.0))) {
				held[own] = 1;
			}
		}
		for (int own = 0; own < columns; own++) {
			if (held[own]) {
				for (int other = 0; other < columns; other++) {
					hessian[static_cast<size_t>(std::max(own, other)) * columns + std::min(own, other)] = own == other ? 1.0 : 0.0;
				}
				slope[own] = 0.0;
			}
		}
		mju_cholFactor(hessian.data(), columns, 0.0);
		mju_cholSolve(change.data(), hessian.data(), slope.data(), columns);
		double most = 0.0;
		for (int own = 0; own < columns; own++) {
			change[own] = std::clamp(change[own], -0.5, 0.5);
			most = std::max(most, std::fabs(change[own]));
		}
		for (int dof = 0; dof < model->nv; dof++) {
			full[dof] = body.column[dof] < 0 ? 0.0 : change[body.column[dof]];
		}
		mj_integratePos(model, data->qpos, full.data(), 1.0);
		for (int joint = 0; joint < model->njnt; joint++) {
			if (model->jnt_type[joint] != mjJNT_FREE && model->jnt_limited[joint] && body.column[model->jnt_dofadr[joint]] >= 0) {
				double& place = data->qpos[model->jnt_qposadr[joint]];
				place = std::clamp(place, model->jnt_range[2 * joint], model->jnt_range[2 * joint + 1]);
			}
		}
		if (most < 1e-5) {
			break;
		}
	}
	body.follow();
}

// Butterworth's filter of the second order, there and back, on a run that is carried on past both ends by its mirror.
void smooth(std::vector<double>& values, int columns, double hertz) {
	const int count = static_cast<int>(values.size()) / columns;
	const int past = std::min(count - 1, 60);
	const double k = std::tan(PI * hertz * TICK_SECONDS), root = std::sqrt(2.0);
	const double all = 1.0 / (1.0 + root * k + k * k);
	const double b0 = k * k * all, b1 = 2.0 * b0, a1 = 2.0 * (k * k - 1.0) * all, a2 = (1.0 - root * k + k * k) * all;
	std::vector<double> line(count + 2 * past);
	for (int column = 0; column < columns; column++) {
		const double first = values[column], last = values[static_cast<size_t>(count - 1) * columns + column];
		for (int index = 0; index < static_cast<int>(line.size()); index++) {
			const int at = index - past;
			line[index] = at < 0 ? 2.0 * first - values[static_cast<size_t>(-at) * columns + column]
				: at >= count	 ? 2.0 * last - values[static_cast<size_t>(2 * (count - 1) - at) * columns + column]
								 : values[static_cast<size_t>(at) * columns + column];
		}
		for (int way = 0; way < 2; way++) {
			double x1 = line[0], x2 = line[0], y1 = line[0], y2 = line[0];
			for (double& value : line) {
				const double y = b0 * value + b1 * x1 + b0 * x2 - a1 * y1 - a2 * y2;
				x2 = x1;
				x1 = value;
				y2 = y1;
				y1 = y;
				value = y;
			}
			std::reverse(line.begin(), line.end());
		}
		for (int at = 0; at < count; at++) {
			values[static_cast<size_t>(at) * columns + column] = line[at + past];
		}
	}
}

double share_of(std::vector<double> values, double share) {
	std::sort(values.begin(), values.end());
	return values[static_cast<size_t>((values.size() - 1) * share)];
}

} // namespace

int main(int count, char** arguments) {
	const bool exchange = count > 1 && std::strcmp(arguments[1], "--exchange") == 0;
	const int first_argument = exchange ? 2 : 1;
	if (count < first_argument + 3) {
		return 2;
	}
	Body body;
	if (!body.load(arguments[first_argument])) {
		std::printf("the skeleton does not load\n");
		return 1;
	}
	std::vector<Clip> clips(count - first_argument - 2);
	for (size_t index = 0; index < clips.size(); index++) {
		if (!clips[index].read(arguments[first_argument + 2 + index])) {
			std::printf("not a clip: %s\n", arguments[first_argument + 2 + index]);
			return 1;
		}
	}
	size_t standing = 0;
	for (size_t index = 0; index < clips.size(); index++) {
		if (clips[index].name == "idle") {
			standing = index;
		}
	}
	place_chest(body, clips[standing]);
	const int places = static_cast<int>(body.model->nq);
	std::string out("MUSCLMO1");
	const int counts[2] = { static_cast<int>(clips.size()), places };
	out.append(reinterpret_cast<const char*>(counts), 8);
	bool good = true;
	for (const Clip& clip : clips) {
		std::vector<std::vector<double>> solved;
		mj_resetData(body.model, body.data);
		std::vector<double> before(body.model->qpos0, body.model->qpos0 + places);
		for (int frame = 0; frame < clip.frames; frame++) {
			double wanted[POINTS * 3];
			targets(body, clip, frame, wanted);
			if (exchange) { // the control: each foot is sent after the other
				for (int axis = 0; axis < 3; axis++) {
					std::swap(wanted[3 * 4 + axis], wanted[3 * 5 + axis]);
				}
			}
			if (frame == 0) {
				// The pelvis first faces as the line of the hips has it.
				double across[3], about[4];
				mju_sub3(across, wanted, wanted + 3);
				const double up[3] = { 0.0, 0.0, 1.0 };
				mju_axisAngle2Quat(about, up, std::atan2(-across[0], across[1]));
				mju_mulQuat(body.data->qpos + 3, about, body.model->qpos0 + 3);
				for (int axis = 0; axis < 3; axis++) {
					body.data->qpos[axis] = 0.5 * (wanted[axis] + wanted[3 + axis]);
				}
				before.assign(body.data->qpos, body.data->qpos + places);
				for (int again = 0; again < 20; again++) {
					solve(body, wanted, before, STEPS);
					before.assign(body.data->qpos, body.data->qpos + places);
				}
			}
			solve(body, wanted, before, STEPS);
			before.assign(body.data->qpos, body.data->qpos + places);
			solved.push_back(before);
		}
		// A hundred a second.
		const int frames = static_cast<int>((clip.frames - 1) / clip.rate / TICK_SECONDS + 1e-6) + 1;
		std::vector<double> all;
		for (int frame = 1; frame < clip.frames; frame++) {
			if (mju_dot(&solved[frame][3], &solved[frame - 1][3], 4) < 0.0) {
				mju_scl(&solved[frame][3], &solved[frame][3], -1.0, 4);
			}
		}
		for (int tick = 0; tick < frames; tick++) {
			const double at = tick * TICK_SECONDS * clip.rate;
			const int first = std::min(static_cast<int>(at), clip.frames - 2);
			for (int place = 0; place < places; place++) {
				all.push_back(solved[first][place] + (at - first) * (solved[first + 1][place] - solved[first][place]));
			}
		}
		const bool runs = clip.name.find("jog") != std::string::npos || clip.name.find("run") != std::string::npos;
		smooth(all, places, runs ? RUN_HERTZ : WALK_HERTZ);
		// How far it is from the clip, and how high it stands.
		std::vector<double> off[POINTS], soles;
		for (int tick = 0; tick < frames; tick++) {
			double* place = &all[static_cast<size_t>(tick) * places];
			mju_copy(body.data->qpos, place, places);
			body.follow();
			mju_copy(place, body.data->qpos, places);
			soles.push_back(body.lowest());
			double at[POINTS * 3], wanted[POINTS * 3], wanted_after[POINTS * 3];
			body.points(at);
			const double source = tick * TICK_SECONDS * clip.rate;
			const int first = std::min(static_cast<int>(source), clip.frames - 2);
			targets(body, clip, first, wanted);
			targets(body, clip, first + 1, wanted_after);
			for (int point = 0; point < POINTS; point++) {
				double here[3];
				for (int axis = 0; axis < 3; axis++) {
					here[axis] = wanted[3 * point + axis] + (source - first) * (wanted_after[3 * point + axis] - wanted[3 * point + axis]);
				}
				off[point].push_back(mju_dist3(here, at + 3 * point));
			}
		}
		// Somebody who does not run has a foot down at every moment: its sole is the floor. Of one who runs, the lower quarter.
		const double floor = share_of(soles, runs ? 0.25 : 0.5);
		for (int tick = 0; tick < frames; tick++) {
			all[static_cast<size_t>(tick) * places + 2] -= floor;
		}
		double legs_mean = 0.0, legs_most = 0.0, rest_mean = 0.0;
		const char* worst = "";
		for (int point = 0; point < POINTS; point++) {
			double mean = 0.0;
			for (const double value : off[point]) {
				mean += value / frames;
			}
			if (point < LEG_POINTS) {
				legs_mean = std::max(legs_mean, mean);
				legs_most = std::max(legs_most, share_of(off[point], 0.99));
			} else if (mean > rest_mean) {
				rest_mean = mean;
				worst = PAIRS[point].joint;
			}
		}
		const bool fits = legs_mean <= LEGS_MEAN && legs_most <= LEGS_MOST;
		good = good && fits;
		std::printf("%-20s %5d frames %s: legs %.0f mm off, 99 of 100 under %.0f; the rest at most %.0f (%s); raised %.0f mm; soles from %.0f to %.0f mm\n",
			clip.name.c_str(), frames, fits ? "fits" : "FAIL", legs_mean * 1e3, legs_most * 1e3, rest_mean * 1e3, worst, -floor * 1e3,
			(share_of(soles, 0.01) - floor) * 1e3, (share_of(soles, 0.99) - floor) * 1e3);
		char name[32] = {};
		std::memcpy(name, clip.name.data(), std::min<size_t>(clip.name.size(), 31));
		out.append(name, 32);
		out.append(reinterpret_cast<const char*>(&frames), 4);
		for (const double value : all) {
			const float number = static_cast<float>(value);
			out.append(reinterpret_cast<const char*>(&number), 4);
		}
	}
	std::printf("%s\n", good ? "MOTIONS fit" : "MOTIONS do not fit");
	if (good) {
		std::ofstream(arguments[first_argument + 1], std::ios::binary).write(out.data(), static_cast<std::streamsize>(out.size()));
	}
	mj_deleteData(body.data);
	mj_deleteModel(body.model);
	return good ? 0 : 1;
}
