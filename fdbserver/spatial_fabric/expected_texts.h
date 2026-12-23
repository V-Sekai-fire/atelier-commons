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
// Every text here was assembled from the stock procedures' own CONCAT calls and Format_ functions
// (MetaversalCorp/MSF_Map_Db at 2bbea1a0), not from what the guest printed. No stock database was run to
// get them, so they are our reading of that source: a misreading would pass every gate that uses them.
// They are in one place so that the guest's gate and both carriers' gates judge against the same texts.
#ifndef FDBSERVER_SPATIAL_FABRIC_EXPECTED_TEXTS_H
#define FDBSERVER_SPATIAL_FABRIC_EXPECTED_TEXTS_H

#include "fdbserver/spatial_fabric/byte_text.h"
#include "fdbserver/spatial_fabric/canonical_json.h"

#include <string>

namespace spatial_fabric {

// An object's members from pName to pBound, as Format_Name_P, Format_Type_P, Format_Owner, Format_Resource,
// Format_Transform and Format_Bound write them for the object `expected_open_data` opens.
inline std::string expected_members(const std::string& name) {
	return "\"pName\": { \"wsRMPObjectId\": \"" + name +
	       "\" }, "
	       "\"pType\": { \"bType\": 1, \"bSubtype\": 0, \"bFiction\": 0, \"bMovable\": 1 }, "
	       "\"pOwner\": { \"twRPersonaIx\": 1 }, "
	       "\"pResource\": { \"qwResource\": 0, \"sName\": \"\", \"sReference\": \"/objects/stool.glb\" }, "
	       "\"pTransform\": { \"Position\": [0,5e-1,1e+1], \"Rotation\": [0,0,0,1], \"Scale\": [1,1,1] }, "
	       "\"pBound\": { \"Max\": [2.5e-1,2.5,5] }";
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

// call_RMRoot_Select for root 1 as the stock install seeds it, after `event_count` events.
inline std::string expected_root_text(int event_count) {
	return "{ \"pObjectHead\": { \"wClass_Parent\": 52, \"twParentIx\": 1, \"wClass_Object\": 70, \"twObjectIx\": 1, "
	       "\"wFlags\": 32, \"twEventIz\": " +
	       std::to_string(event_count) +
	       " }, \"twRMRootIx\": 1, \"pName\": { \"wsRMRootId\": \"Root\" }, \"pOwner\": { \"twRPersonaIx\": 1 } }";
}

// call_RMPObject_Select for an object under root 1: flags 32 when it is the one asked for, 16 when listed.
inline std::string expected_physical_text(int index,
                                          int flags,
                                          int event_count,
                                          const std::string& members,
                                          int children) {
	return "{ \"pObjectHead\": { \"wClass_Parent\": 70, \"twParentIx\": 1, \"wClass_Object\": 73, \"twObjectIx\": " +
	       std::to_string(index) + ", \"wFlags\": " + std::to_string(flags) +
	       ", \"twEventIz\": " + std::to_string(event_count) + " }, \"twRMPObjectIx\": " + std::to_string(index) +
	       ", " + members + ", \"nChildren\": " + std::to_string(children) + " }";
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

// call_RMRoot_Event_RMPObject_Open's event, as etl_Events writes it: on the root, the child whole.
inline std::string expected_open_event(int child_index, int root_event_count, const std::string& members) {
	return as_sent("{ \"sType\": \"RMPOBJECT_OPEN\", \"pControl\": { \"wClass_Object\": 70, \"twObjectIx\": 1, "
	               "\"wClass_Child\": 73, \"twChildIx\": " +
	               std::to_string(child_index) + ", \"wFlags\": 1, \"twEventIz\": " + std::to_string(root_event_count) +
	               " }, \"pObject\": { }, \"pChild\": { " + members + " }, \"pChange\": { } }");
}

// call_RMPObject_Event_Name's event: on the object itself, no child.
inline std::string expected_name_event(int index, int event_count, const std::string& name) {
	return as_sent(
	    "{ \"sType\": \"NAME\", \"pControl\": { \"wClass_Object\": 73, \"twObjectIx\": " + std::to_string(index) +
	    ", \"wClass_Child\": 0, \"twChildIx\": 0, \"wFlags\": 16, \"twEventIz\": " + std::to_string(event_count) +
	    " }, \"pObject\": { \"pName\": { \"wsRMPObjectId\": \"" + name + "\" } }, \"pChild\": { }, \"pChange\": { } }");
}

inline std::string expected_error(int code, const std::string& message) {
	return "{\"nResult\":-2,\"aResultSet\":[[{\"dwError\":" + std::to_string(code) + ",\"sError\":\"" + message +
	       "\"}]]}";
}

} // namespace spatial_fabric

#endif
