package com.ftbs.flight;

import com.ftbs.common.config.AppTime;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

@Service
@Transactional(readOnly = true)
public class FlightSearchService {

    private final FlightRepository flights;
    private final Clock clock;

    public FlightSearchService(FlightRepository flights, Clock clock) {
        this.flights = flights;
        this.clock = clock;
    }

    public FlightSearchResponse search(FlightSearchRequest request) {
        List<FlightResponse> outbound = searchDay(
                request.origin(), request.destination(), request.departureDate(), request.passengers());

        List<FlightResponse> inbound = request.tripType() == TripType.ROUND_TRIP
                ? searchDay(request.destination(), request.origin(), request.returnDate(), request.passengers())
                : null;

        return new FlightSearchResponse(request.tripType(), request.passengers(), outbound, inbound);
    }

    private List<FlightResponse> searchDay(String origin, String destination, LocalDate date, int passengers) {
        Instant dayStart = date.atStartOfDay(AppTime.ZONE).toInstant();
        Instant dayEnd = date.plusDays(1).atStartOfDay(AppTime.ZONE).toInstant();
        Instant now = clock.instant();
        Instant from = dayStart.isAfter(now) ? dayStart : now;

        return flights.search(origin, destination, from, dayEnd, passengers).stream()
                .map(FlightResponse::from)
                .toList();
    }
}
