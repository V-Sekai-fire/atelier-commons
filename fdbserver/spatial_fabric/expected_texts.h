/*
 * expected_texts.h
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// The answers and events the map gates expect, written out by hand.
//
// Every text here was assembled from the stock database's text as design/stock/physical.md section 3 and
// root.md section 3 give it for the version-003 branch (MetaversalCorp/MSF_Map_Db at 8fd13614), not from what
// the guest printed. No stock database was run to get them, so they are our reading of that source: a
// misreading would pass every gate that uses them. They are in one place so that the guest's gate and both
// carriers' gates judge against the same texts.
#ifndef FDBSERVER_SPATIAL_FABRIC_EXPECTED_TEXTS_H
#define FDBSERVER_SPATIAL_FABRIC_EXPECTED_TEXTS_H

#include "fdbserver/spatial_fabric/byte_text.h"
#include "fdbserver/spatial_fabric/canonical_json.h"

#include <string>

namespace spatial_fabric {

// An object's members from bType to Resource, as Format_Type_P, Format_Name, Format_Position, Format_Rotation,
// Format_Scale, Format_Bound and Format_Resource write them for the object `expected_open_data` opens.
inline std::string expected_members(const std::string& name) {
	return "\"bType\": 1, \"bSubtype\": 0, \"bFiction\": 0, \"bMovable\": 1, \"wsName\": \"" + name +
	       "\", \"dp3Position\": [0,5e-1,1e+1], \"dq4Rotation\": [0,0,0,1], \"dd3Scale\": [1,1,1], "
	       "\"dd3Bound\": [2.5e-1,2.5,5], "
	       "\"Resource\": { \"qwResource\": 0, \"sName\": \"\", \"sReference\": \"/objects/stool.glb\" }";
}

// The data of an RMRoot:rmpobject_open that opens that object under root 1.
inline std::string expected_open_data(const std::string& name) {
	return "{\"twRMRootIx\":1,\"Name_wsRMPObjectId\":\"" + name +
	       "\",\"Type_bType\":1,\"Type_bSubtype\":0,\"Type_bFiction\":0,"
	       "\"Type_bMovable\":1,\"Owner_twRPersonaIx\":1,\"Resource_qwResource\":0,\"Resource_sName\":\"\","
	       "\"Resource_sReference\":\"/objects/stool.glb\",\"Transform_Position_dX\":0,\"Transform_Position_dY\":0.5,"
	       "\"Transform_Position_dZ\":10,\"Transform_Rotation_dX\":0,\"Transform_Rotation_dY\":0,"
	       "\"Transform_Rotation_dZ\":0,\"Transform_Rotation_dW\":1,\"Transform_Scale_dX\":1,\"Transform_Scale_dY\":1,"
	       "\"Transform_Scale_dZ\":1,\"Bound_dX\":0.25,\"Bound_dY\":2.5,\"Bound_dZ\":5}";
}

// Format_ObjectHead: the parent, the object itself, its count of events, and the flags of this text.
inline std::string expected_head(int parent_class,
                                 int parent_index,
                                 int object_class,
                                 int index,
                                 int event_count,
                                 int flags) {
	return "\"ObjectHead\": { \"Parent\": { \"wClass\": " + std::to_string(parent_class) +
	       ", \"twObjectIx\": " + std::to_string(parent_index) +
	       " }, \"Self\": { \"wClass\": " + std::to_string(object_class) +
	       ", \"twObjectIx\": " + std::to_string(index) + " }, \"twEventIz\": " + std::to_string(event_count) +
	       ", \"wFlags\": " + std::to_string(flags) + " }";
}

// Json_RMRoot for root 1 of a new map, after `event_count` events. Its parent is class 0, index 0, as the
// vendor's schema page has it.
inline std::string expected_root_text(int event_count) {
	return "{ " + expected_head(0, 0, 70, 1, event_count, 32) + ", \"wsName\": \"Root\" }";
}

// Json_RMPObject for an object under root 1: flags 32 when it is the one asked for, 16 when listed.
inline std::string expected_physical_text(int index,
                                          int flags,
                                          int event_count,
                                          const std::string& members,
                                          int children) {
	return "{ " + expected_head(70, 1, 73, index, event_count, flags) + ", " + members +
	       ", \"nChildren\": " + std::to_string(children) + " }";
}

// The data of an RMRoot:rmtobject_open under this root, with no coordinates: the transform is kept as it is sent.
inline std::string expected_terrestrial_open_data(const std::string& root, const std::string& name) {
	return "{\"twRMRootIx\":" + root + ",\"Name_wsRMTObjectId\":\"" + name +
	       "\",\"Type_bType\":1,\"Type_bSubtype\":0,\"Type_bFiction\":0,"
	       "\"Owner_twRPersonaIx\":1,\"Resource_qwResource\":0,\"Resource_sName\":\"\",\"Resource_sReference\":\"\","
	       "\"Transform_Position_dX\":0,\"Transform_Position_dY\":0,\"Transform_Position_dZ\":0,"
	       "\"Transform_Rotation_dX\":0,\"Transform_Rotation_dY\":0,\"Transform_Rotation_dZ\":0,"
	       "\"Transform_Rotation_dW\":1,\"Transform_Scale_dX\":1,\"Transform_Scale_dY\":1,\"Transform_Scale_dZ\":1,"
	       "\"Bound_dX\":4,\"Bound_dY\":4,\"Bound_dZ\":4,\"Properties_bLockToGround\":0,\"Properties_bYouth\":0,"
	       "\"Properties_bAdult\":0,\"Properties_bAvatar\":0,\"bCoord\":0,\"dA\":null,\"dB\":null,\"dC\":null}";
}

// Json_RMTObject for that object, asked for by itself: design/stock/terrestrial.md 4.
inline std::string expected_terrestrial_text(const std::string& root,
                                             const std::string& index,
                                             const std::string& name) {
	return "{\"ObjectHead\":{\"Parent\":{\"wClass\":70,\"twObjectIx\":" + root +
	       "},\"Self\":{\"wClass\":72,\"twObjectIx\":" + index +
	       "},\"twEventIz\":0,\"wFlags\":32},\"bType\":1,\"bSubtype\":0,\"bFiction\":0,\"wsName\":\"" + name +
	       "\",\"dp3Position\":[0,0,0],\"dq4Rotation\":[0,0,0,1],\"dd3Scale\":[1,1,1],\"dd3Bound\":[4,4,4],"
	       "\"Resource\":{\"qwResource\":0,\"sName\":\"\",\"sReference\":\"\"},"
	       "\"bLockToGround\":0,\"bYouth\":0,\"bAdult\":0,\"bAvatar\":0,\"nChildren\":0}";
}

// One row of a record set holding an object's text.
// An object or an event is written here as the database's text, and sent as JavaScript would write that.
inline std::string as_sent(const std::string& text) {
	std::string sent;
	canonical_json(text, sent);
	return sent;
}

inline std::string expected_object_row(const std::string& text) {
	std::string row = "{\"Object\":";
	append_json_string(row, as_sent(text));
	row += "}";
	return row;
}

// Format_Control: the object an event is on, the child it names, its flags and the object's count before it.
inline std::string expected_control(int object_class,
                                    int index,
                                    int child_class,
                                    int child_index,
                                    int flags,
                                    int event_count) {
	return "\"pControl\": { \"Self\": { \"wClass\": " + std::to_string(object_class) +
	       ", \"twObjectIx\": " + std::to_string(index) +
	       " }, \"Child\": { \"wClass\": " + std::to_string(child_class) +
	       ", \"twObjectIx\": " + std::to_string(child_index) + " }, \"wFlags\": " + std::to_string(flags) +
	       ", \"twEventIz\": " + std::to_string(event_count) + " }";
}

// call_RMRoot_Event_RMPObject_Open's event, as etl_Events writes it: on the root, the child whole.
inline std::string expected_open_event(int child_index, int root_event_count, const std::string& members) {
	return as_sent("{ \"sType\": \"RMPOBJECT_OPEN\", " + expected_control(70, 1, 73, child_index, 1, root_event_count) +
	               ", \"pObject\": { }, \"pChild\": { " + members + " }, \"pChange\": { } }");
}

// call_RMPObject_Event_Name's event: on the object itself, no child.
inline std::string expected_name_event(int index, int event_count, const std::string& name) {
	return as_sent("{ \"sType\": \"NAME\", " + expected_control(73, index, 0, 0, 16, event_count) +
	               ", \"pObject\": { \"wsName\": \"" + name + "\" }, \"pChild\": { }, \"pChange\": { } }");
}

inline std::string expected_error(int code, const std::string& message) {
	return "{\"nResult\":-2,\"aResultSet\":[[{\"dwError\":" + std::to_string(code) + ",\"sError\":\"" + message +
	       "\"}]]}";
}

} // namespace spatial_fabric

#endif
