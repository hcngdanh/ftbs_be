package com.ftbs.flight;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.Instant;
import java.util.List;
import java.util.UUID;

public interface FlightRepository extends JpaRepository<Flight, UUID> {

    @Query("""
            SELECT f FROM Flight f
            WHERE f.origin = :origin
              AND f.destination = :destination
              AND f.departureAt >= :from
              AND f.departureAt < :to
              AND f.availableSeats >= :minSeats
            ORDER BY f.departureAt ASC, f.id ASC
            """)
    List<Flight> search(@Param("origin") String origin,
                        @Param("destination") String destination,
                        @Param("from") Instant from,
                        @Param("to") Instant to,
                        @Param("minSeats") int minSeats);
}
