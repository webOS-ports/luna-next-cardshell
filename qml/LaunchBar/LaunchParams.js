/*
 * Copyright (C) 2026 Herman van Hazendonk <github.com@herrie.org>
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>
 */

.pragma library

// A launch point's params, as the launcher's models keep them and as a launch
// takes them.
//
// A bookmark or a web app put on the launcher with addLaunchPoint is a launch
// point of its app's, and its params are what make it more than the app: a
// browser bookmark is the browser plus { target: <address> }. They go in the
// models as JSON text, because a ListModel role keeps the type it gets first,
// and FullLauncher's drag placeholder gives the "params" role an empty string.

// For a model: the params, as text; "" for none.
function toModel(params) {
    if (!params) return "";
    if (typeof params === "string") return params;
    try {
        return JSON.stringify(params);
    } catch (e) {
        return "";
    }
}

// For a launch: the params kept in a model, as an object; {} for none, or for
// anything that is not an object's JSON.
function fromModel(params) {
    if (!params) return {};
    if (typeof params === "object") return params;
    try {
        var parsed = JSON.parse(params);
        return (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : {};
    } catch (e) {
        return {};
    }
}
