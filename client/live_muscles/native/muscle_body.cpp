/*
 * muscle_body.cpp
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 */
#include "muscle_body.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>
#include <ctime>

namespace live_muscles {

namespace {

// A sole this near the floor in the motion may push on it: retargeted motions leave a planted foot a few millimetres up.
constexpr double SOLE_NEAR_FLOOR = 0.010;
constexpr double SOLE_OFF_FLOOR = 0.025; // from here on it does not push at all
constexpr double SOLE_FORCE_MOST = 1000.0; // newtons an edge of a sole's point
constexpr double FLOOR_FORCE_SCALE = 300.0;
constexpr int EDGES = 4;

// This thread's own time on the processor where the system tells it, so that a busy machine does not count.
double seconds_now() {
#ifdef __linux__
	timespec now;
	clock_gettime(CLOCK_THREAD_CPUTIME_ID, &now);
	return now.tv_sec + now.tv_nsec * 1e-9;
#else
	return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
#endif
}

// mju_muscleDynamics without its smoothing: how fast an activation goes to an excitation.
double muscle_time(const double* times, double excitation, double activation) {
	const double effort = 0.5 + 1.5 * activation;
	return excitation > activation ? times[0] * effort : times[1] / effort;
}

} // namespace

void BoundedLeastSquares::resize(int row_count, int column_count) {
	rows = row_count;
	columns = column_count;
	matrix.assign(static_cast<size_t>(rows) * columns, 0.0);
	low.assign(columns, 0.0);
	high.assign(columns, 1.0);
	solution.assign(columns, 0.0);
	products.assign(columns, 0.0);
	changes.assign(columns, 0.0);
	if (static_cast<int>(dual.size()) != rows) {
		dual.assign(rows, 0.0);
		wanted.assign(rows, 0.0);
		softness.assign(rows, 1.0);
		slope.assign(rows, 0.0);
		step.assign(rows, 0.0);
		hessian.assign(static_cast<size_t>(rows) * rows, 0.0);
	}
}

void BoundedLeastSquares::follow() {
	for (int column = 0; column < columns; column++) {
		const double* entries = &matrix[static_cast<size_t>(column) * rows];
		double product = 0.0;
		for (int row = 0; row < rows; row++) {
			product += entries[row] * dual[row];
		}
		products[column] = product;
		solution[column] = std::clamp(product, low[column], high[column]);
	}
}

bool BoundedLeastSquares::solve(int most_iterations) {
	follow();
	for (iterations = 0; iterations < most_iterations; iterations++) {
		std::fill(hessian.begin(), hessian.end(), 0.0);
		for (int row = 0; row < rows; row++) {
			slope[row] = softness[row] * softness[row] * dual[row] - wanted[row];
			hessian[static_cast<size_t>(row) * rows + row] = softness[row] * softness[row];
		}
		for (int column = 0; column < columns; column++) {
			const double* entries = &matrix[static_cast<size_t>(column) * rows];
			const double held = solution[column];
			if (held != 0.0) {
				for (int row = 0; row < rows; row++) {
					slope[row] += entries[row] * held;
				}
			}
			if (products[column] > low[column] && products[column] < high[column]) {
				for (int row = 0; row < rows; row++) {
					const double entry = entries[row];
					if (entry != 0.0) {
						double* line = &hessian[static_cast<size_t>(row) * rows];
						for (int other = 0; other <= row; other++) {
							line[other] += entry * entries[other];
						}
					}
				}
			}
		}
		gradient = 0.0;
		for (int row = 0; row < rows; row++) {
			gradient = std::max(gradient, std::fabs(slope[row]) / softness[row]);
		}
		if (gradient < 1e-3) {
			return true;
		}
		mju_cholFactor(hessian.data(), rows, 0.0);
		mju_cholSolve(step.data(), hessian.data(), slope.data(), rows);
		// The value along the step is convex with pieces of parabolas: its slope is followed to zero, bracketed.
		for (int column = 0; column < columns; column++) {
			const double* entries = &matrix[static_cast<size_t>(column) * rows];
			double change = 0.0;
			for (int row = 0; row < rows; row++) {
				change -= entries[row] * step[row];
			}
			changes[column] = change;
		}
		double constant = 0.0;
		double rise = 0.0;
		for (int row = 0; row < rows; row++) {
			const double soft = softness[row] * softness[row];
			constant -= (soft * dual[row] - wanted[row]) * step[row];
			rise += soft * step[row] * step[row];
		}
		double near_end = 0.0;
		double far_end = 0.0;
		double length = 1.0;
		for (int probe = 0; probe < 20; probe++) {
			double along = constant + length * rise;
			double bend = rise;
			for (int column = 0; column < columns; column++) {
				const double product = products[column] + length * changes[column];
				along += changes[column] * std::clamp(product, low[column], high[column]);
				if (product > low[column] && product < high[column]) {
					bend += changes[column] * changes[column];
				}
			}
			(along < 0.0 ? near_end : far_end) = length;
			if (std::fabs(along) <= 1e-3 * std::fabs(constant)) {
				break;
			}
			length -= along / bend;
			if (length <= near_end || (far_end > 0.0 && length >= far_end)) {
				length = far_end > 0.0 ? 0.5 * (near_end + far_end) : 2.0 * near_end;
			}
		}
		for (int row = 0; row < rows; row++) {
			dual[row] -= length * step[row];
		}
		follow();
	}
	return false;
}

MuscleBody::~MuscleBody() {
	mj_deleteData(data);
	mj_deleteData(motion);
	mj_deleteModel(model);
}

bool MuscleBody::load(const void* bytes, int size, std::string& error) {
	mjVFS* files = new mjVFS;
	mj_defaultVFS(files);
	mj_addBufferVFS(files, "body.mjb", bytes, size);
	model = mj_loadModel("body.mjb", files);
	mj_deleteVFS(files);
	delete files;
	if (model == nullptr || model->njnt == 0 || model->jnt_type[0] != mjJNT_FREE || model->na != model->nu) {
		error = "the muscle body's model does not load, or has no free pelvis";
		return false;
	}
	// The model gives every joint of a limb a hundredth of a kilogram square metre of its own but the toes, whose own is a
	// hundred times less: too little for a control of ten milliseconds.
	for (int dof = 6; dof < model->nv; dof++) {
		model->dof_armature[dof] = std::max(model->dof_armature[dof], 0.01);
	}
	// Its joints damp stiffly for steps this long: the integrator that takes the damping into the step.
	model->opt.integrator = mjINT_IMPLICITFAST;
	model->opt.timestep = 0.01 / steps_a_tick;
	data = mj_makeData(model);
	motion = mj_makeData(model);
	column_of.assign(model->nv, 0);
	leader_of.resize(model->nv);
	ratio.assign(model->nv, 1.0);
	curvature.assign(model->nv, 0.0);
	for (int dof = 0; dof < model->nv; dof++) {
		leader_of[dof] = dof;
	}
	for (int equality = 0; equality < model->neq; equality++) {
		if (model->eq_type[equality] != mjEQ_JOINT || model->eq_obj2id[equality] < 0) {
			error = "the muscle body has an equality that ties no joint to another";
			return false;
		}
		Follower follower;
		follower.joint = model->eq_obj1id[equality];
		follower.leader = model->eq_obj2id[equality];
		mju_copy(follower.coefficients, model->eq_data + mjNEQDATA * equality, 5);
		followers.push_back(follower);
		const int dof = model->jnt_dofadr[follower.joint];
		column_of[dof] = -1;
		leader_of[dof] = model->jnt_dofadr[follower.leader];
	}
	reduced = 0;
	for (int dof = 0; dof < model->nv; dof++) {
		if (column_of[dof] >= 0) {
			column_of[dof] = reduced++;
		}
	}
	for (int geom = 0; geom < model->ngeom; geom++) {
		if (model->geom_type[geom] == mjGEOM_CAPSULE && model->geom_contype[geom] != 0) {
			foot_geoms.push_back(geom);
		}
	}
	for (int muscle = 0; muscle < model->nu; muscle++) {
		std::string name = mj_id2name(model, mjOBJ_ACTUATOR, muscle);
		int other = -1;
		for (const char* side : { "_r", "_l", "_R", "_L" }) {
			const size_t at = name.rfind(side);
			if (at != std::string::npos && at + 2 == name.size()) {
				name[at + 1] = static_cast<char>(name[at + 1] ^ ('r' ^ 'l'));
				other = mj_name2id(model, mjOBJ_ACTUATOR, name.c_str());
				break;
			}
		}
		twin.push_back(other < 0 ? muscle : other);
	}
	for (const char* name : { "pelvis", "femur_r", "tibia_r", "talus_r", "toes_r", "femur_l", "tibia_l", "talus_l", "toes_l",
			 "thoracic12", "thoracic1", "head_neck", "humerus_r", "ulna_r", "hand_r", "humerus_l", "ulna_l", "hand_l" }) {
		compared.push_back(mj_name2id(model, mjOBJ_BODY, name));
	}
	activation.assign(model->nu, 0.0);
	full_acceleration.resize(model->nv);
	load_force.resize(model->nv);
	scratch.resize(model->nv);
	difference.resize(model->nv);
	return true;
}

// The ratio of each follower's speed to its leader's, and how that ratio changes.
void MuscleBody::reduce() {
	for (const Follower& follower : followers) {
		const int leader_place = model->jnt_qposadr[follower.leader];
		const double at = data->qpos[leader_place] - model->qpos0[leader_place];
		const double* c = follower.coefficients;
		const int dof = model->jnt_dofadr[follower.joint];
		ratio[dof] = c[1] + at * (2.0 * c[2] + at * (3.0 * c[3] + at * 4.0 * c[4]));
		curvature[dof] = 2.0 * c[2] + at * (6.0 * c[3] + at * 12.0 * c[4]);
	}
}

void MuscleBody::restart(const double* place, const double* velocity) {
	mj_resetData(model, data);
	mju_copy(data->qpos, place, model->nq);
	mju_copy(data->qvel, velocity, model->nv);
	std::fill(solver.dual.begin(), solver.dual.end(), 0.0);
	mj_fwdPosition(model, data);
	mj_fwdVelocity(model, data);
	TickReport report;
	std::fill(full_acceleration.begin(), full_acceleration.end(), 0.0);
	const std::vector<double> still(model->nv, 0.0);
	// A tick so long that every activation can be reached.
	find_activations(1e9, place, velocity, still.data(), false, report);
	if (!silence) {
		mju_copy(data->act, activation.data(), model->na);
	}
	last_push.assign(data->qfrc_applied, data->qfrc_applied + model->nv);
}

void MuscleBody::find_activations(double tick_seconds, const double* place, const double* velocity,
	const double* acceleration, bool feedback, TickReport& report) {
	const int dofs = model->nv;
	reduce();
	mju_copy(motion->qpos, place, model->nq);
	mj_kinematics(model, motion);

	// The wanted acceleration: the motion's, and a pull back to it.
	mju_copy(full_acceleration.data(), acceleration, dofs);
	if (feedback) {
		mj_differentiatePos(model, difference.data(), 1.0, data->qpos, place);
		for (int dof = 0; dof < dofs; dof++) {
			const double pull = dof < 6 ? root_stiffness : stiffness;
			full_acceleration[dof] += pull * difference[dof] + 2.0 * std::sqrt(pull) * (velocity[dof] - data->qvel[dof]);
		}
	}
	for (int dof = 0; dof < dofs; dof++) {
		if (column_of[dof] < 0) {
			const int leader = leader_of[dof];
			full_acceleration[dof] = ratio[dof] * full_acceleration[leader] + curvature[dof] * data->qvel[leader] * data->qvel[leader];
		}
	}

	// Forces the muscles, the floor and the pelvis must give, with each follower's counted on its leader.
	const bool floor_known = feedback && !plan_floor;
	if (floor_known) {
		// The floor gives what the simulation's own contacts will give for these accelerations.
		mju_copy(data->qacc, full_acceleration.data(), dofs);
		mj_inverseSkip(model, data, mjSTAGE_VEL, 1);
		mju_copy(load_force.data(), data->qfrc_inverse, dofs);
	} else {
		mj_mulM(model, data, load_force.data(), full_acceleration.data());
		for (int dof = 0; dof < dofs; dof++) {
			load_force[dof] += data->qfrc_bias[dof] - data->qfrc_passive[dof];
		}
	}

	struct Sole {
		double point[3];
		int body;
		double share; // of its full push that it may give
	};
	std::vector<Sole> soles;
	for (const int geom : floor_known ? std::vector<int>() : foot_geoms) {
		const double* centre = data->geom_xpos + 3 * geom;
		const double* turn = data->geom_xmat + 9 * geom;
		const double radius = model->geom_size[3 * geom];
		const double half = model->geom_size[3 * geom + 1];
		for (const double end : { -half, half }) {
			Sole sole;
			for (int axis = 0; axis < 3; axis++) {
				sole.point[axis] = centre[axis] + end * turn[3 * axis + 2];
			}
			sole.point[2] -= radius;
			sole.body = model->geom_bodyid[geom];
			// The motion says when a foot is down, not the simulated foot: that one is a few millimetres off either way.
			const double height = motion->geom_xpos[3 * geom + 2] + end * motion->geom_xmat[9 * geom + 8] - radius;
			sole.share = std::clamp((SOLE_OFF_FLOOR - height) / (SOLE_OFF_FLOOR - SOLE_NEAR_FLOOR), 0.0, 1.0);
			if (sole.share > 0.0) {
				soles.push_back(sole);
			}
		}
	}

	const int muscles = model->nu;
	solver.resize(reduced, muscles + static_cast<int>(soles.size()) * EDGES);
	for (int row = 0; row < reduced; row++) {
		solver.softness[row] = row < 3 ? root_force_softness : row < 6 ? root_torque_softness : 0.0;
		solver.wanted[row] = 0.0;
	}
	for (int dof = 0; dof < dofs; dof++) {
		solver.wanted[column_of[leader_of[dof]]] += ratio[dof] * load_force[dof];
		if (dof >= 6) {
			// A light foot is thrown farther by a torque that is missing than a heavy thigh, and is held to that.
			const double inertia = ratio[dof] * ratio[dof] * data->qM[model->dof_Madr[dof]];
			double& soft = solver.softness[column_of[leader_of[dof]]];
			soft = std::min(joint_softness, std::max(joint_softness_least, soft + joint_softness_inertia * inertia));
		}
	}
	for (int muscle = 0; muscle < muscles; muscle++) {
		const double length = data->actuator_length[muscle];
		const double* range = model->actuator_lengthrange + 2 * muscle;
		const double* parameters = model->actuator_gainprm + mjNGAIN * muscle;
		const double gain = mju_muscleGain(length, data->actuator_velocity[muscle], range, model->actuator_acc0[muscle], parameters);
		const double rest = mju_muscleBias(length, range, model->actuator_acc0[muscle], model->actuator_biasprm + mjNBIAS * muscle);
		double* entries = &solver.matrix[static_cast<size_t>(muscle) * reduced];
		const int first = data->moment_rowadr[muscle];
		for (int entry = first; entry < first + data->moment_rownnz[muscle]; entry++) {
			const int dof = data->moment_colind[entry];
			const int row = column_of[leader_of[dof]];
			const double arm = ratio[dof] * data->actuator_moment[entry];
			entries[row] += arm * gain;
			solver.wanted[row] -= arm * rest;
		}
		// What can be reached within the tick from the present activation: Thelen's bounds.
		const double* times = model->actuator_dynprm + mjNDYN * muscle;
		double least = data->act[muscle];
		double most = least;
		const double step = tick_seconds / steps_a_tick;
		for (int part = 0; part < steps_a_tick; part++) {
			least += (0.0 - least) * std::min(1.0, step / muscle_time(times, 0.0, least));
			most += (1.0 - most) * std::min(1.0, step / muscle_time(times, 1.0, most));
		}
		solver.low[muscle] = std::max(0.0, least);
		solver.high[muscle] = std::min(1.0, most);
	}

	for (int row = 6; row < reduced; row++) {
		report.wanted_torque += std::fabs(solver.wanted[row]);
	}

	// Pushes of the floor: along the edges of a pyramid of friction, for each near point of a sole.
	std::vector<double> jacobian(3 * static_cast<size_t>(dofs));
	pushes.resize(soles.size() * EDGES * dofs);
	const double friction = model->geom_friction[3 * foot_geoms[0]];
	for (size_t index = 0; index < soles.size(); index++) {
		mj_jac(model, data, jacobian.data(), nullptr, soles[index].point, soles[index].body);
		for (int edge = 0; edge < EDGES; edge++) {
			const int column = muscles + static_cast<int>(index) * EDGES + edge;
			double* entries = &solver.matrix[static_cast<size_t>(column) * reduced];
			const double along[3] = { edge == 0 ? friction : edge == 1 ? -friction : 0.0,
				edge == 2 ? friction : edge == 3 ? -friction : 0.0, 1.0 };
			for (int dof = 0; dof < dofs; dof++) {
				const double push = along[0] * jacobian[dof] + along[1] * jacobian[dofs + dof] + along[2] * jacobian[2 * dofs + dof];
				pushes[(index * EDGES + edge) * static_cast<size_t>(dofs) + dof] = push * FLOOR_FORCE_SCALE;
				entries[column_of[leader_of[dof]]] += ratio[dof] * push * FLOOR_FORCE_SCALE;
			}
			solver.high[column] = soles[index].share * SOLE_FORCE_MOST / FLOOR_FORCE_SCALE;
		}
	}

	solver.solve();
	report.solver_iterations = solver.iterations;
	std::copy(solver.solution.begin(), solver.solution.begin() + muscles, activation.begin());
	for (size_t column = muscles; column < solver.solution.size(); column++) {
		report.floor_force += solver.solution[column] * FLOOR_FORCE_SCALE;
	}

	// What is left over is the softness squared times the dual: on the pelvis a force from nowhere, on a joint a lack.
	double left[6];
	lacking.assign(model->nv, 0.0);
	for (int row = 0; row < reduced; row++) {
		const double rest = solver.softness[row] * solver.softness[row] * solver.dual[row];
		if (row < 6) {
			left[row] = rest;
		} else {
			report.missing_torque += std::fabs(rest);
			lacking[row] = rest;
		}
	}
	report.root_force = mju_norm3(left);
	report.root_torque = mju_norm3(left + 3);
	mju_zero(data->qfrc_applied, dofs);
	if (floor_as_planned) {
		for (size_t push = 0; push < soles.size() * EDGES; push++) {
			mju_addToScl(data->qfrc_applied, &pushes[push * dofs], solver.solution[muscles + push], dofs);
		}
	}
	if (apply_root_force) {
		const double force_share = std::min(1.0, root_force_most / std::max(1e-9, report.root_force));
		const double torque_share = std::min(1.0, root_torque_most / std::max(1e-9, report.root_torque));
		mju_addToScl3(data->qfrc_applied, left, force_share);
		mju_addToScl3(data->qfrc_applied + 3, left + 3, torque_share);
		report.root_force *= force_share;
		report.root_torque *= torque_share;
	}
	for (const double value : activation) {
		report.mean_activation += value / muscles;
		report.saturated += value > 0.99 ? 1 : 0;
	}
}

TickReport MuscleBody::tick(Mode mode, const double* place, const double* velocity, const double* acceleration) {
	TickReport report;
	const double began = seconds_now();
	const double step_seconds = model->opt.timestep;
	const double tick_seconds = steps_a_tick * step_seconds;
	if (mode == Mode::Computed) {
		mju_copy(data->qpos, place, model->nq);
		mju_copy(data->qvel, velocity, model->nv);
		mj_fwdPosition(model, data);
		mj_fwdVelocity(model, data);
		find_activations(tick_seconds, place, velocity, acceleration, false, report);
		for (int muscle = 0; muscle < model->nu; muscle++) {
			data->act[muscle] = silence ? 0.0 : activation[swap_sides ? twin[muscle] : muscle];
		}
		report.control_seconds = seconds_now() - began;
	} else {
		if (floor_as_planned) {
			model->opt.disableflags |= mjDSBL_CONTACT;
		}
		mj_step1(model, data);
		const double stepped = seconds_now();
		find_activations(tick_seconds, place, velocity, acceleration, true, report);
		report.control_seconds = seconds_now() - stepped;
		const std::vector<double> push(data->qfrc_applied, data->qfrc_applied + model->nv);
		for (int part = 0; part < steps_a_tick; part++) {
			if (part > 0) {
				mj_step1(model, data);
			}
			// The pushes grow with the activations: a toe is light, and flies when one is there before the other.
			const double share = (part + 1.0) / steps_a_tick;
			for (int dof = 0; dof < model->nv; dof++) {
				data->qfrc_applied[dof] = last_push[dof] + share * (push[dof] - last_push[dof]);
			}
			for (int muscle = 0; muscle < model->nu; muscle++) {
				const double now = data->act[muscle];
				const double target = silence ? 0.0 : activation[swap_sides ? twin[muscle] : muscle];
				const double change = (target - now) / (steps_a_tick - part);
				const double* times = model->actuator_dynprm + mjNDYN * muscle;
				const double excitation = now + change * muscle_time(times, change > 0.0 ? 1.0 : 0.0, now) / step_seconds;
				data->ctrl[muscle] = std::clamp(excitation, 0.0, 1.0);
			}
			mj_step2(model, data);
		}
		if (!floor_as_planned) {
			report.floor_force = 0.0;
		}
		for (int contact = 0; contact < data->ncon; contact++) {
			double force[6];
			mj_contactForce(model, data, contact, force);
			report.floor_force += force[0];
		}
		last_push = push;
		report.step_seconds = seconds_now() - began - report.control_seconds;
	}
	mj_kinematics(model, data);
	for (const int body : compared) {
		const double apart = mju_dist3(data->xpos + 3 * body, motion->xpos + 3 * body);
		report.joint_error += apart / static_cast<double>(compared.size());
		report.joint_error_most = std::max(report.joint_error_most, apart);
	}
	return report;
}

// By the engine's own muscles, and not by the solver's word.
double MuscleBody::torque_off() {
	mj_fwdActuation(model, data);
	std::vector<double> off(reduced, 0.0), needed(reduced, 0.0);
	for (int dof = 0; dof < model->nv; dof++) {
		const int row = column_of[leader_of[dof]];
		needed[row] += ratio[dof] * load_force[dof];
		off[row] += ratio[dof] * (load_force[dof] - data->qfrc_actuator[dof] - data->qfrc_applied[dof]);
	}
	double all_off = 0.0, all = 0.0;
	for (int row = 6; row < reduced; row++) {
		all_off += std::fabs(off[row]);
		all += std::fabs(needed[row]);
	}
	return all_off / all;
}

} // namespace live_muscles
