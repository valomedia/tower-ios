//
// Copyright (c) 2026 valo.media GmbH
// All rights reserved.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as
// published by the Free Software Foundation, either version 3 of the
// License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import Foundation

/// HTTP dependencies supplied to API clients, including signed photo uploads.
struct APITransport {

    /// The session used for every request made by this client.
    let session: URLSession

    /// Resolves the Tower endpoint for each request so Settings changes take effect without relaunching.
    let towerEndpoint: () -> String

    /// Production networking; construction does not read preferences or start requests.
    static let live = APITransport(session: .shared, towerEndpoint: { Settings.endpointPreference })
}
