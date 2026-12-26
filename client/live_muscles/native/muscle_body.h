/*
 * muscle_body.h
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 */
#pragma once

#include <mujoco/mujoco.h>

#include <string>
#include <vector>

// A body of bones and muscles that follows a motion. Each tick asks for the accelerations that bring the bones back
// to the motion, finds muscle activations (and forces of the floor on the feet) that give them, and then either steps
// the body with those activations or only shows them. The method is computed muscle control: Thelen, Anderson and
// Delp, "Generating dynamic simulations of movement using computed muscle control", Journal of Biomechanics 2003.
namespace live_muscles {

// Least x'x/2 + (b - A x)' S^-1 (b - A x)/2 with low <= x <= high, S the diagonal of softness squared. Solved in
// the few unknowns of its dual, x = clamp(A' y), by Newton's method with a line search. y is the warm start.
class BoundedLeastSquares {
public:
	int rows = 0;
	int columns = 0;
	std::vector<double> matrix; // a column after another
	std::vector<double> wanted;
	std::vector<double> softness;
	std::vector<double> low;
	std::vector<double> high;
	std::vector<double> dual;
	std::vector<double> solution;
	int iterations = 0;
	double gradient = 0.0; // what is left of the condition of the least, largest row, over the softness

	void resize(int row_count, int column_count);
	bool solve(int most_iterations = 40);

private:
	void follow(); // the solution the dual stands for
	std::vector<double> products, changes, slope, hessian, step;
};

enum class Mode {
	Simulated, // the bones are moved by the muscles, the floor and the reported force on the pelvis
	Computed, // the bones are the motion's own; the activations are what it would take
};

struct TickReport {
	double root_force = 0.0; // newtons, on the pelvis, from nowhere
	double root_torque = 0.0;
	double wanted_torque = 0.0; // sum over the joints of the torque asked for, and of what the muscles leave over
	double missing_torque = 0.0;
	double joint_error = 0.0; // metres, mean and largest over the compared bodies
	double joint_error_most = 0.0;
	double mean_activation = 0.0;
	double floor_force = 0.0; // what the floor truly gives in the step; the solver's share when only computed
	int saturated = 0; // muscles at full activation
	int solver_iterations = 0;
	double control_seconds = 0.0;
	double step_seconds = 0.0;
};

class MuscleBody {
public:
	~MuscleBody();
	MuscleBody() = default;
	MuscleBody(const MuscleBody&) = delete;
	MuscleBody& operator=(const MuscleBody&) = delete;

	bool load(const void* bytes, int size, std::string& error);
	// Puts the bones where the motion is, with activations that hold it.
	void restart(const double* place, const double* velocity);
	// The motion at the end of the tick: qpos, qvel and qacc.
	TickReport tick(Mode mode, const double* place, const double* velocity, const double* acceleration);
	// After a computed tick: what the shown activations leave of the joints' torques, as a share of all of them.
	double torque_off();

	mjModel* model = nullptr;
	mjData* data = nullptr; // the body
	mjData* motion = nullptr; // the bones of the motion, for the error
	int steps_a_tick = 2;
	double stiffness = 400.0; // of the pull back to the motion, a second squared; damping is critical
	double root_stiffness = 400.0;
	double root_force_softness = 2.0; // newtons that cost as much as one muscle at full activation
	double root_torque_softness = 1.0;
	double joint_softness = 0.3;
	double joint_softness_least = 0.3;
	double joint_softness_inertia = 1.0; // radians a second squared
	bool apply_root_force = true;
	double root_force_most = 1e9; // newtons, and newton metres: the simulated pelvis gets no more
	double root_torque_most = 1e9;
	bool plan_floor = true; // simulated: the floor's forces are chosen by the solver, not foretold from the contacts
	// Simulated: the floor pushes as the solver chose, as gait laboratories put measured pushes on a model, and the
	// contacts of the engine are off.
	bool floor_as_planned = true;
	// Controls that must fail.
	bool silence = false; // no muscle is excited
	bool swap_sides = false; // each muscle gets the activation of its twin on the other side
	std::vector<double> activation; // what the solver wants, per muscle
	std::vector<double> lacking; // torque the muscles leave over, per joint that leads itself
	std::vector<int> compared; // bodies whose places are compared with the motion

private:
	struct Follower { // a joint that an equality ties to another
		int joint, leader;
		double coefficients[5];
	};
	void reduce();
	void find_activations(double tick_seconds, const double* place, const double* velocity, const double* acceleration,
		bool feedback, TickReport& report);

	std::vector<Follower> followers;
	std::vector<int> column_of; // dof to reduced row, or -1 for a follower
	std::vector<int> leader_of; // dof to the dof that leads it, or itself
	std::vector<double> ratio, curvature; // of a follower to its leader
	std::vector<double> pushes, last_push, reduced_acceleration, full_acceleration, load_force, scratch, difference;
	std::vector<int> foot_geoms;
	std::vector<int> twin;
	int reduced = 0;
	BoundedLeastSquares solver;
	std::vector<double> excitation_target;
};

} // namespace live_muscles
