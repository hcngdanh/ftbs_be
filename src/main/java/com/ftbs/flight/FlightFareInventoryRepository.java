package com.ftbs.flight;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;
import java.util.UUID;

public interface FlightFareInventoryRepository extends JpaRepository<FlightFareInventory, UUID> {

    @Query("""
            SELECT i FROM FlightFareInventory i
            JOIN FETCH i.fareClass fc
            WHERE i.flight.id IN :flightIds
              AND i.availableSeats >= :minSeats
              AND fc.active = TRUE
            ORDER BY i.baseFare ASC
            """)
    List<FlightFareInventory> findAvailable(@Param("flightIds") Collection<UUID> flightIds,
                                            @Param("minSeats") int minSeats);
}
