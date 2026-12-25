/*
 * muscle_body_run.cpp
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 */
#include "muscle_body.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iterator>

// Runs the muscle body along one motion and prints a line of numbers about it.
// muscle_body_run MODEL.mjb MOTION.qpos simulated|computed [name=value ...] [out=PREFIX]
// MOTION.qpos: 32-bit floats, a row of qpos for each hundredth of a second.

namespace {

std::vector<char> read_file(const char* path) {
	std::ifstream file(path, std::ios::binary);
	return { std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>() };
}

double share(std::vector<double> values, double part) {
	std::sort(values.begin(), values.end());
	return values.empty() ? 0.0 : values[std::min(values.size() - 1, static_cast<size_t>(part * values.size()))];
}

double mean(const std::vector<double>& values) {
	double total = 0.0;
	for (const double value : values) {
		total += value;
	}
	return values.empty() ? 0.0 : total / values.size();
}

} // namespace

int main(int count, char** arguments) {
	const std::vector<char> model = read_file(arguments[1]);
	const std::vector<char> bytes = read_file(arguments[2]);
	const live_muscles::Mode mode =
		std::string(arguments[3]) == "computed" ? live_muscles::Mode::Computed : live_muscles::Mode::Simulated;
	live_muscles::MuscleBody body;
	std::string error;
	if (!body.load(model.data(), static_cast<int>(model.size()), error)) {
		std::fprintf(stderr, "%s\n", error.c_str());
		return 2;
	}
	std::string prefix;
	int loops = 1;
	for (int index = 4; index < count; index++) {
		const std::string argument = arguments[index];
		const std::string name = argument.substr(0, argument.find('='));
		const std::string text = argument.substr(argument.find('=') + 1);
		const double value = std::atof(text.c_str());
		if (name == "out") {
			prefix = text;
		} else if (name == "loops") {
			loops = static_cast<int>(value);
		} else if (name == "steps") {
			body.steps_a_tick = static_cast<int>(value);
			body.model->opt.timestep = 0.01 / value;
		} else if (name == "integrator") {
			body.model->opt.integrator = static_cast<int>(value);
		} else if (name == "stiffness") {
			body.stiffness = value;
		} else if (name == "root_stiffness") {
			body.root_stiffness = value;
		} else if (name == "root_force_softness") {
			body.root_force_softness = value;
		} else if (name == "root_torque_softness") {
			body.root_torque_softness = value;
		} else if (name == "joint_softness") {
			body.joint_softness = value;
		} else if (name == "root_force_most") {
			body.root_force_most = value;
		} else if (name == "root_torque_most") {
			body.root_torque_most = value;
		} else if (name == "plan_floor") {
			body.plan_floor = value != 0.0;
		} else if (name == "floor_as_planned") {
			body.floor_as_planned = value != 0.0;
		} else if (name == "joint_softness_least") {
			body.joint_softness_least = value;
		} else if (name == "joint_softness_inertia") {
			body.joint_softness_inertia = value;
		} else if (name == "root") {
			body.apply_root_force = value != 0.0;
		} else if (name == "silence") {
			body.silence = value != 0.0;
		} else if (name == "swap_sides") {
			body.swap_sides = value != 0.0;
		} else {
			std::fprintf(stderr, "no such setting: %s\n", name.c_str());
			return 2;
		}
	}
	const int places = body.model->nq;
	const int dofs = body.model->nv;
	const float* floats = reinterpret_cast<const float*>(bytes.data());
	const int frames = static_cast<int>(bytes.size() / sizeof(float) / places);
	std::vector<double> place(floats, floats + static_cast<size_t>(frames) * places);
	std::vector<double> velocity(static_cast<size_t>(frames) * dofs), acceleration(static_cast<size_t>(frames) * dofs);
	std::vector<double> before(dofs), after(dofs);
	for (int frame = 1; frame + 1 < frames; frame++) {
		mj_differentiatePos(body.model, before.data(), 0.01, &place[(frame - 1) * places], &place[frame * places]);
		mj_differentiatePos(body.model, after.data(), 0.01, &place[frame * places], &place[(frame + 1) * places]);
		for (int dof = 0; dof < dofs; dof++) {
			velocity[frame * dofs + dof] = 0.5 * (before[dof] + after[dof]);
			acceleration[frame * dofs + dof] = (after[dof] - before[dof]) / 0.01;
		}
	}
	const double weight = mj_getTotalmass(body.model) * 9.81;
	std::ofstream poses, activations, table, lacks;
	if (!prefix.empty()) {
		poses.open(prefix + ".poses", std::ios::binary);
		activations.open(prefix + ".activations", std::ios::binary);
		table.open(prefix + ".csv");
		lacks.open(prefix + ".lacking", std::ios::binary);
		table << "root_newtons,root_torque,wanted,missing,error,error_most,activation,floor,saturated,iterations,control,step\n";
	}
	std::vector<double> total, control, root_force, root_torque, missing, error_mean, error_most, effort, floor_share, iterations;
	double wanted_sum = 0.0, missing_sum = 0.0;
	int fell = -1;
	unsigned long long digest = 1469598103934665603ULL;
	for (int loop = 0; loop < loops; loop++) {
		body.restart(&place[places], &velocity[dofs]);
		for (int frame = 2; frame + 1 < frames; frame++) {
			const live_muscles::TickReport report =
				body.tick(mode, &place[frame * places], &velocity[frame * dofs], &acceleration[frame * dofs]);
			total.push_back((report.control_seconds + report.step_seconds) * 1e3);
			control.push_back(report.control_seconds * 1e3);
			root_force.push_back(report.root_force);
			root_torque.push_back(report.root_torque);
			wanted_sum += report.wanted_torque;
			missing_sum += report.missing_torque;
			missing.push_back(report.missing_torque / std::max(1.0, report.wanted_torque));
			error_mean.push_back(report.joint_error * 1e3);
			error_most.push_back(report.joint_error_most * 1e3);
			effort.push_back(report.mean_activation);
			floor_share.push_back(report.floor_force / weight);
			iterations.push_back(report.solver_iterations);
			if (fell < 0 && !(report.joint_error_most < 0.3)) {
				fell = frame;
			}
			for (const double value : body.activation) {
				unsigned long long bits;
				std::memcpy(&bits, &value, sizeof(bits));
				digest = (digest ^ bits) * 1099511628211ULL;
			}
			if (loop == 0 && !prefix.empty()) {
				const std::vector<float> pose(body.data->qpos, body.data->qpos + places);
				const std::vector<float> active(body.data->act, body.data->act + body.model->na);
				const std::vector<float> lacking(body.lacking.begin(), body.lacking.end());
				lacks.write(reinterpret_cast<const char*>(lacking.data()), lacking.size() * sizeof(float));
				poses.write(reinterpret_cast<const char*>(pose.data()), pose.size() * sizeof(float));
				activations.write(reinterpret_cast<const char*>(active.data()), active.size() * sizeof(float));
				table << report.root_force << ',' << report.root_torque << ',' << report.wanted_torque << ',' << report.missing_torque
					  << ',' << report.joint_error << ',' << report.joint_error_most << ',' << report.mean_activation << ','
					  << report.floor_force << ',' << report.saturated << ',' << report.solver_iterations << ','
					  << report.control_seconds << ',' << report.step_seconds << '\n';
			}
		}
	}
	std::printf("ticks %zu  ms p50 %.2f p99 %.2f max %.2f (control p50 %.2f)  error mm mean %.1f p99 %.1f most %.1f  "
				"pelvis N p50 %.0f p99 %.0f max %.0f = %.0f%% %.0f%% %.0f%% of weight, Nm p50 %.0f p99 %.0f  "
				"torque missing %.1f%% (tick p99 %.1f%%)  activation %.3f  floor %.2f of weight  iterations %.1f  fell %d  digest %016llx\n",
		total.size(), share(total, 0.5), share(total, 0.99), share(total, 1.0), share(control, 0.5), mean(error_mean),
		share(error_mean, 0.99), share(error_most, 1.0), share(root_force, 0.5), share(root_force, 0.99), share(root_force, 1.0),
		100 * share(root_force, 0.5) / weight, 100 * share(root_force, 0.99) / weight, 100 * share(root_force, 1.0) / weight,
		share(root_torque, 0.5), share(root_torque, 0.99), 100 * missing_sum / wanted_sum, 100 * share(missing, 0.99), mean(effort),
		mean(floor_share), mean(iterations), fell, digest);
	return 0;
}
