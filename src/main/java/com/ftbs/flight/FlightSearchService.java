package com.ftbs.flight;

import com.ftbs.common.config.AppTime;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static java.util.stream.Collectors.groupingBy;
import static java.util.stream.Collectors.mapping;
import static java.util.stream.Collectors.toList;

@Service
@Transactional(readOnly = true)
public class FlightSearchService {

    private final FlightRepository flights;
    private final FlightFareInventoryRepository inventories;
    private final Clock clock;

    public FlightSearchService(FlightRepository flights, FlightFareInventoryRepository inventories, Clock clock) {
        this.flights = flights;
        this.inventories = inventories;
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

        List<Flight> found = flights.search(origin, destination, from, dayEnd, FlightStatus.BOOKABLE, passengers);
        if (found.isEmpty()) {
            return List.of();
        }

        Map<UUID, List<FareResponse>> faresByFlight = inventories
                .findAvailable(found.stream().map(Flight::getId).toList(), passengers).stream()
                .collect(groupingBy(i -> i.getFlight().getId(), mapping(FareResponse::from, toList())));

        return found.stream()
                .map(f -> FlightResponse.from(f, faresByFlight.getOrDefault(f.getId(), List.of())))
                .toList();
    }
}
