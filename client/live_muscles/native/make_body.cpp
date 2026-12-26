/*
 * make_body.cpp
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 */
// make_body MS-Human-700.xml body.mjb
// The skeleton of the muscles, out of MS-Human-700 of the MuJoCo Menagerie (Apache-2.0). Changed: the pelvis's six joints
// are one free joint; there is a floor; the meshes and all shapes are taken out but those that muscles wrap around and
// those of the feet that stand on the floor; every body keeps the mass it had with them. The muscles, joints and masses
// are compared with the whole model, and nothing is written when one differs.
#include <mujoco/mujoco.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <set>
#include <string>
#include <vector>

namespace {

mjSpec* read(const char* path) {
	char error[1000] = {};
	mjSpec* spec = mj_parseXML(path, nullptr, error, sizeof(error));
	if (spec == nullptr) {
		std::printf("%s: %s\n", path, error);
		return nullptr;
	}
	std::vector<mjsElement*> gone;
	for (const char* name : { "pelvis_tz", "pelvis_ty", "pelvis_tx", "pelvis_tilt", "pelvis_list", "pelvis_rotation" }) {
		gone.push_back(mjs_findElement(spec, mjOBJ_JOINT, name));
	}
	for (mjsElement* element : gone) {
		if (element == nullptr || mjs_delete(spec, element) != 0) {
			std::printf("the pelvis does not have the joints it had\n");
			return nullptr;
		}
	}
	mjs_setName(mjs_addFreeJoint(mjs_findBody(spec, "pelvis"))->element, "root");
	mjsGeom* floor = mjs_addGeom(mjs_findBody(spec, "world"), nullptr);
	mjs_setName(floor->element, "floor");
	floor->type = mjGEOM_PLANE;
	floor->size[0] = floor->size[1] = 0.0;
	floor->size[2] = 0.05;
	floor->contype = 0;
	floor->conaffinity = 1;
	return spec;
}

mjModel* compile(mjSpec* spec) {
	mjModel* model = mj_compile(spec, nullptr);
	if (model == nullptr) {
		std::printf("%s\n", mjs_getError(spec));
	}
	return model;
}

std::string name_of(mjsElement* element) {
	return mjs_getString(mjs_getName(element));
}

double apart(const mjtNum* first, const mjtNum* second, int count) {
	double most = 0.0;
	for (int index = 0; index < count; index++) {
		most = std::max(most, std::fabs(first[index] - second[index]));
	}
	return most;
}

} // namespace

int main(int count, char** arguments) {
	if (count != 3) {
		return 2;
	}
	mjSpec* whole_spec = read(arguments[1]);
	mjModel* whole = whole_spec == nullptr ? nullptr : compile(whole_spec);
	mjSpec* spec = whole == nullptr ? nullptr : read(arguments[1]);
	if (spec == nullptr) {
		return 1;
	}
	std::set<std::string> wrapped;
	for (int wrap = 0; wrap < whole->nwrap; wrap++) {
		if (whole->wrap_type[wrap] == mjWRAP_SPHERE || whole->wrap_type[wrap] == mjWRAP_CYLINDER) {
			wrapped.insert(mj_id2name(whole, mjOBJ_GEOM, whole->wrap_objid[wrap]));
		}
	}
	std::vector<mjsElement*> gone;
	for (mjsElement* element = mjs_firstElement(spec, mjOBJ_GEOM); element != nullptr; element = mjs_nextElement(spec, element)) {
		mjsGeom* geom = mjs_asGeom(element);
		if (geom->type == mjGEOM_PLANE) {
			continue;
		}
		if ((geom->type == mjGEOM_MESH || (geom->contype == 0 && geom->conaffinity == 0)) && wrapped.count(name_of(element)) == 0) {
			gone.push_back(element);
		} else if (geom->contype != 0) {
			geom->contype = 1; // with the floor alone
			geom->conaffinity = 0;
		}
	}
	for (mjsElement* element = mjs_firstElement(spec, mjOBJ_MESH); element != nullptr; element = mjs_nextElement(spec, element)) {
		gone.push_back(element);
	}
	for (mjsElement* element : gone) {
		mjs_delete(spec, element);
	}
	for (mjsElement* element = mjs_firstElement(spec, mjOBJ_BODY); element != nullptr; element = mjs_nextElement(spec, element)) {
		const int body = mj_name2id(whole, mjOBJ_BODY, name_of(element).c_str());
		if (body <= 0) {
			continue; // the world
		}
		mjsBody* to = mjs_asBody(element);
		to->explicitinertial = 1;
		to->mass = whole->body_mass[body];
		mju_copy3(to->ipos, whole->body_ipos + 3 * body);
		mju_copy4(to->iquat, whole->body_iquat + 4 * body);
		mju_copy3(to->inertia, whole->body_inertia + 3 * body);
	}
	mjModel* model = compile(spec);
	if (model == nullptr) {
		return 1;
	}
	const bool same_size = model->nq == whole->nq && model->nv == whole->nv && model->nu == whole->nu && model->nbody == whole->nbody;
	double most = 1e9;
	if (same_size) {
		mjData* first = mj_makeData(whole);
		mjData* second = mj_makeData(model);
		unsigned random = 1;
		for (int place = 7; place < model->nq; place++) {
			random = random * 1664525u + 1013904223u;
			first->qpos[place] = second->qpos[place] = 0.2 * (random >> 8) / 16777216.0;
		}
		mj_forward(whole, first);
		mj_forward(model, second);
		most = std::max({ apart(whole->body_mass, model->body_mass, model->nbody), apart(whole->body_inertia, model->body_inertia, 3 * model->nbody),
			apart(whole->actuator_lengthrange, model->actuator_lengthrange, 2 * model->nu), apart(whole->actuator_acc0, model->actuator_acc0, model->nu),
			apart(first->actuator_length, second->actuator_length, model->nu) });
		mj_deleteData(first);
		mj_deleteData(second);
	}
	std::printf("BODY %d muscles, %d joints, %.4f kg; %d shapes of %d; at most %g off the whole model\n", static_cast<int>(model->nu),
		static_cast<int>(model->njnt), mj_getTotalmass(model), static_cast<int>(model->ngeom), static_cast<int>(whole->ngeom), most);
	if (model->nu != 700 || most > 1e-9) {
		return 1;
	}
	mj_saveModel(model, arguments[2], nullptr, 0);
	return 0;
}
