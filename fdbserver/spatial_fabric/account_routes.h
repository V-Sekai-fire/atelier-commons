/*
 * account_routes.h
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

// The router of a hub's HTTP face: every route under /api/v1 and the page at /device, one table, and what
// serves each. gates/scripts/spatial_fabric_contract.sh reads the table and holds design/asyncapi.yaml to it.
#ifndef FDBSERVER_SPATIAL_FABRIC_ACCOUNT_ROUTES_H
#define FDBSERVER_SPATIAL_FABRIC_ACCOUNT_ROUTES_H

#include "fdbserver/spatial_fabric/account_service.h"
#include "fdbserver/spatial_fabric/directory_service.h"
#include "fdbserver/spatial_fabric/http_route.h"
#include "fdbserver/spatial_fabric/inventory_service.h"
#include "fdbserver/spatial_fabric/login_service.h"
#include "fdbserver/spatial_fabric/map_dispatch.h"

#include "flow/flow.h"

#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace spatial_fabric {

// ---- the router -----------------------------------------------------------------------------------------

enum AccountHandler : int {
	ACCOUNT_SESSION_CREATE = 1,
	ACCOUNT_SESSION_READ,
	ACCOUNT_SESSION_DELETE,
	ACCOUNT_SESSION_RENEW,
	ACCOUNT_DEVICE_CODE,
	ACCOUNT_DEVICE_TOKEN,
	ACCOUNT_DEVICE_LOOK,
	ACCOUNT_DEVICE_APPROVE,
	ACCOUNT_DEVICE_DENY,
	ACCOUNT_DEVICE_PAGE,
	ACCOUNT_LOGIN_START,
	ACCOUNT_LOGIN_CALLBACK,
	ACCOUNT_NATIVE_LOGIN_START,
	ACCOUNT_NATIVE_LOGIN_CALLBACK,
	ACCOUNT_NATIVE_LOGIN_REDEEM,
	DIRECTORY_JOIN,
	INVENTORY_LIST,
	INVENTORY_ADD,
	INVENTORY_READ,
	INVENTORY_TAKE,
};

inline const Route ACCOUNT_ROUTES[] = {
	{ "POST", "/api/v1/session", ACCOUNT_SESSION_CREATE },
	{ "GET", "/api/v1/session", ACCOUNT_SESSION_READ },
	{ "DELETE", "/api/v1/session", ACCOUNT_SESSION_DELETE },
	{ "POST", "/api/v1/session/renew", ACCOUNT_SESSION_RENEW },
	{ "POST", "/api/v1/device/code", ACCOUNT_DEVICE_CODE },
	{ "POST", "/api/v1/device/token", ACCOUNT_DEVICE_TOKEN },
	{ "GET", "/api/v1/device", ACCOUNT_DEVICE_LOOK },
	{ "POST", "/api/v1/device/approve", ACCOUNT_DEVICE_APPROVE },
	{ "POST", "/api/v1/device/deny", ACCOUNT_DEVICE_DENY },
	{ "GET", "/device", ACCOUNT_DEVICE_PAGE },
	{ "GET", "/api/v1/login/:provider", ACCOUNT_LOGIN_START },
	{ "GET", "/api/v1/login/:provider/callback", ACCOUNT_LOGIN_CALLBACK },
	{ "GET", "/api/v1/login/native/:provider", ACCOUNT_NATIVE_LOGIN_START },
	{ "GET", "/api/v1/login/native/:provider/callback", ACCOUNT_NATIVE_LOGIN_CALLBACK },
	{ "POST", "/api/v1/login/native/token", ACCOUNT_NATIVE_LOGIN_REDEEM },
	{ "GET", "/api/v1/directory/:class/:index", DIRECTORY_JOIN },
	{ "GET", "/api/v1/inventory", INVENTORY_LIST },
	{ "POST", "/api/v1/inventory", INVENTORY_ADD },
	{ "GET", "/api/v1/inventory/:entry", INVENTORY_READ },
	{ "DELETE", "/api/v1/inventory/:entry", INVENTORY_TAKE },
};

// Whether a path is the router's. Every other path is a file of the map.
inline bool account_route_claims(std::string_view path) {
	return path == "/device" || path == "/api/v1" || path.rfind("/api/v1/", 0) == 0;
}

// A field of a body may become a row's value, and a value is at most 100,000 bytes.
constexpr size_t ACCOUNT_BODY_MOST = 65536;

// Whether a page of another site had the browser send this as a form. A browser asks first before it sends JSON to
// another site, and a form it just sends, with the answer's cookie taken as this host's.
inline bool cross_site_form(const AccountService* service, const HttpRequest& request) {
	const std::string* origin = find_header(request, "origin");
	const std::string* type = find_header(request, "content-type");
	if (request.method == "GET" || origin == nullptr ||
	    (type != nullptr && to_lowercase(*type).rfind("application/json", 0) == 0)) {
		return false;
	}
	const std::string& base = service->public_base;
	return base.rfind(*origin, 0) != 0 || (base.size() > origin->size() && base[origin->size()] != '/');
}

inline Future<RouteResponse> serve_account_request(MapHub* hub, HttpRequest request) {
	const AccountContext context = account_context(hub);
	std::vector<std::string> segments;
	std::vector<std::string> taken;
	if (!path_segments(request.path, segments)) {
		co_return refuse_bad_request();
	}
	if (request.method == "OPTIONS") {
		RouteResponse preflight;
		preflight.status = 204;
		preflight.headers.push_back(HttpHeader{ "Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS" });
		preflight.headers.push_back(HttpHeader{ "Access-Control-Allow-Headers", "Authorization, Content-Type" });
		preflight.headers.push_back(HttpHeader{ "Access-Control-Max-Age", "600" });
		co_return preflight;
	}
	if (request.body.size() > ACCOUNT_BODY_MOST && context.plant != "body_unbounded") {
		co_return json_refusal(413, "Content Too Large", "content_too_large");
	}
	if (cross_site_form(context.service, request) && context.plant != "cross_site_form") {
		co_return json_refusal(403, "Forbidden", "forbidden");
	}
	const Route* route = match_route(ACCOUNT_ROUTES, request.method, segments, taken);
	RouteResponse response = refuse_not_found();
	try {
		switch (route == nullptr ? 0 : route->handler) {
		case ACCOUNT_SESSION_CREATE: {
			RouteResponse served = co_await serve_session_create(context, request);
			response = std::move(served);
			break;
		}
		case ACCOUNT_SESSION_READ: {
			RouteResponse served = co_await serve_session_read(context, request);
			response = std::move(served);
			break;
		}
		case ACCOUNT_SESSION_DELETE: {
			RouteResponse served = co_await serve_session_delete(context, request);
			response = std::move(served);
			break;
		}
		case ACCOUNT_SESSION_RENEW: {
			RouteResponse served = co_await serve_session_renew(context, request);
			response = std::move(served);
			break;
		}
		case ACCOUNT_DEVICE_CODE: {
			RouteResponse served = co_await serve_device_code(context, request);
			response = std::move(served);
			break;
		}
		case ACCOUNT_DEVICE_TOKEN: {
			RouteResponse served = co_await serve_device_token(context, request);
			response = std::move(served);
			break;
		}
		case ACCOUNT_DEVICE_LOOK: {
			RouteResponse served =
			    co_await serve_device_decision(context, request, DeviceGrantMachine::EventKind::look);
			response = std::move(served);
			break;
		}
		case ACCOUNT_DEVICE_APPROVE: {
			RouteResponse served =
			    co_await serve_device_decision(context, request, DeviceGrantMachine::EventKind::approve);
			response = std::move(served);
			break;
		}
		case ACCOUNT_DEVICE_DENY: {
			RouteResponse served =
			    co_await serve_device_decision(context, request, DeviceGrantMachine::EventKind::deny);
			response = std::move(served);
			break;
		}
		case ACCOUNT_LOGIN_START:
		case ACCOUNT_NATIVE_LOGIN_START: {
			RouteResponse served =
			    co_await serve_login_start(context, request, taken[0], route->handler == ACCOUNT_NATIVE_LOGIN_START);
			response = std::move(served);
			break;
		}
		case ACCOUNT_LOGIN_CALLBACK:
		case ACCOUNT_NATIVE_LOGIN_CALLBACK: {
			RouteResponse served = co_await serve_login_callback(
			    context, request, taken[0], route->handler == ACCOUNT_NATIVE_LOGIN_CALLBACK);
			response = std::move(served);
			break;
		}
		case ACCOUNT_NATIVE_LOGIN_REDEEM: {
			RouteResponse served = co_await serve_login_redeem(context, request);
			response = std::move(served);
			break;
		}
		case DIRECTORY_JOIN: {
			RouteResponse served = co_await serve_directory_join(hub, taken[0], taken[1]);
			response = std::move(served);
			break;
		}
		case INVENTORY_LIST: {
			RouteResponse served = co_await serve_inventory(context, request, InventoryAct::list, "");
			response = std::move(served);
			break;
		}
		case INVENTORY_ADD: {
			RouteResponse served = co_await serve_inventory(context, request, InventoryAct::add, "");
			response = std::move(served);
			break;
		}
		case INVENTORY_READ: {
			RouteResponse served = co_await serve_inventory(context, request, InventoryAct::read, taken[0]);
			response = std::move(served);
			break;
		}
		case INVENTORY_TAKE: {
			RouteResponse served = co_await serve_inventory(context, request, InventoryAct::take, taken[0]);
			response = std::move(served);
			break;
		}
		case ACCOUNT_DEVICE_PAGE:
			response = text_response(200, "text/html; charset=utf-8", DEVICE_PAGE);
			response.headers.push_back(HttpHeader{ "X-Frame-Options", "DENY" });
			response.headers.push_back(HttpHeader{ "Cache-Control", "no-store" });
			break;
		default:
			break;
		}
	} catch (Error& error) {
		// Whatever a request can make the cluster refuse, the request is answered.
		if (error.code() == error_code_actor_cancelled || context.plant == "body_unbounded") {
			throw;
		}
		TraceEvent(SevWarnAlways, "SpatialFabricRouteFailed")
		    .error(error)
		    .detail("Method", route->method)
		    .detail("Route", route->pattern);
		response = json_refusal(500, "Internal Server Error", "internal_server_error");
	}
	co_return response;
}

} // namespace spatial_fabric

#endif
