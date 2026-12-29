package com.ftbs.flight;

import java.util.List;

public record FlightSearchResponse(
        TripType tripType,
        int passengers,
        List<FlightResponse> outbound,
        List<FlightResponse> inbound) {
}
