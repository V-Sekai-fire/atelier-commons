/-
 * StockProofs.lean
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
-/
import MapProcedures
import StockService

/-!
# What holds for every input

`spatial_fabric_stock_compare` holds the two models against one another on scripts. The statements here hold
for every request, every map and every database, and are proved, not run. They reach as far as the service's own
actions: an action that calls a stored procedure runs through `StockSql`'s evaluator, which is written to be run
and not to be reasoned about, so nothing about a procedure is proved here.

Each says that the stock service, with at most the one switch a decision of `design/stock/README.md` turns, and
the model send the same and leave the session the same.
-/
namespace SpatialFabric.Stock

open SpatialFabric.Map (Json)

/-- What the stock service sends: the acknowledgement, the `recover` payload, and the session's new persona. -/
def said (reply : Except Failure Reply) : Option (Option String × Option String × Option Int) :=
  match reply with
  | .ok sent => some (sent.answer, sent.recover, sent.persona)
  | .error _ => none

/-- What the model sends. -/
def model_said (outcome : Option Map.Outcome) : Option (Option String × Option String × Option Int) :=
  outcome.map fun sent => (some sent.acknowledgement, sent.recover, sent.persona)

/-- Both sides read a request's member the same way: the last of that name. -/
theorem member_is_last_member (data : List (String × Json)) (name : String) :
    member data name = Map.lastMember data name := rfl

/-- `logout` is the same function on both sides, as shipped. -/
theorem logout_agrees (service : Service) (database : Database) (map : Map.Map) (persona : Int)
    (data : List (String × Json)) :
    said (serve service database persona "logout" data) = model_said (Map.run Map.stock map persona "logout" data) := by
  simp [serve, procedure_actions, said, model_said, Map.run, Map.logout, Map.stock]

/-- `RMPObject:info` is the same function on both sides, as shipped, where the settings name no file. -/
theorem physical_info_agrees (service : Service) (database : Database) (map : Map.Map) (persona : Int)
    (data : List (String × Json)) (unset : service.info_configured = false) :
    said (serve service database persona "RMPObject:info" data) =
      model_said (Map.run Map.stock map persona "RMPObject:info" data) := by
  simp [serve, procedure_actions, said, model_said, Map.run, Map.physicalInfo, unset]

theorem celestial_info_agrees (service : Service) (database : Database) (map : Map.Map) (persona : Int)
    (data : List (String × Json)) (unset : service.info_configured = false) :
    said (serve service database persona "RMCObject:info" data) =
      model_said (Map.run Map.stock map persona "RMCObject:info" data) := by
  simp [serve, procedure_actions, said, model_said, Map.run, Map.celestial_info, Map.stock, unset]

theorem terrestrial_info_agrees (service : Service) (database : Database) (map : Map.Map) (persona : Int)
    (data : List (String × Json)) (unset : service.info_configured = false) :
    said (serve service database persona "RMTObject:info" data) =
      model_said (Map.run Map.stock map persona "RMTObject:info" data) := by
  simp [serve, procedure_actions, said, model_said, Map.run, Map.terrestrial_info, Map.stock, unset]

/-- With `unsubscribe` acknowledged (rule 5), it is the same function on both sides. -/
theorem unsubscribe_agrees (service : Service) (database : Database) (map : Map.Map) (persona : Int)
    (data : List (String × Json)) (decided : service.acknowledges_unsubscribe = true) :
    said (serve service database persona "unsubscribe" data) =
      model_said (Map.run Map.stock map persona "unsubscribe" data) := by
  simp [serve, procedure_actions, said, model_said, Map.run, Map.unsubscribe, Map.answered, Map.acknowledgementText,
    decided]

/-- With the key taken as a string alone (rule 1) and the key the script uses, `login` is the same function on
both sides. -/
theorem login_agrees (service : Service) (database : Database) (map : Map.Map) (persona : Int)
    (data : List (String × Json)) (decided : service.key_as_string_only = true) (key : service.key = Map.service_key) :
    said (serve service database persona "login" data) = model_said (Map.run Map.stock map persona "login" data) := by
  simp only [serve, procedure_actions, said, model_said, Map.run, Map.login, Map.stock, decided, key,
    member_is_last_member, Map.unanswerable]
  cases Map.lastMember data "acToken64U_RP1" with
  | none => simp
  | some held =>
    cases held with
    | string words => by_cases same : words = Map.service_key <;> simp [same]
    | _ => simp

end SpatialFabric.Stock
