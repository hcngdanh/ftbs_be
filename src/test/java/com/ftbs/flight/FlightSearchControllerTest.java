package com.ftbs.flight;

import com.ftbs.TestcontainersConfiguration;
import com.ftbs.common.config.AppTime;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;

import static org.hamcrest.Matchers.contains;
import static org.hamcrest.Matchers.everyItem;
import static org.hamcrest.Matchers.greaterThanOrEqualTo;
import static org.hamcrest.Matchers.hasItem;
import static org.hamcrest.Matchers.not;
import static org.hamcrest.Matchers.nullValue;
import static org.hamcrest.Matchers.startsWith;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/** Runs against the V2 seed data: the low-seat flights depart in 3 days (see V2__seed_flights.sql). */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class FlightSearchControllerTest {

    private static final String URL = "/api/v1/flights/search";

    @Autowired
    MockMvc mvc;

    @Autowired
    JdbcTemplate jdbc;

    private static String inDays(int days) {
        return LocalDate.now(AppTime.ZONE).plusDays(days).toString();
    }

    private static MockHttpServletRequestBuilder search(String origin, String destination, String date) {
        return get(URL).param("origin", origin).param("destination", destination).param("departureDate", date);
    }

    @Test
    void oneWayReturnsFlightsOfThatDaySortedByDeparture() throws Exception {
        mvc.perform(search("SGN", "HAN", inDays(3)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.tripType").value("ONE_WAY"))
                .andExpect(jsonPath("$.passengers").value(1))
                .andExpect(jsonPath("$.inbound").value(nullValue()))
                .andExpect(jsonPath("$.outbound[*].flightCode")
                        .value(contains("VJ121", "VNA201", "SPA301", "VNA9001", "VJ9002")))
                .andExpect(jsonPath("$.outbound[0].airline").value("VJ"))
                .andExpect(jsonPath("$.outbound[0].airlineName").value("Vietjet Air"))
                .andExpect(jsonPath("$.outbound[0].departureAt").value(startsWith(inDays(3) + "T05:45:00+07:00")))
                .andExpect(jsonPath("$.outbound[0].arrivalAt").value(startsWith(inDays(3) + "T07:55:00+07:00")))
                .andExpect(jsonPath("$.outbound[0].durationMinutes").value(130));
    }

    @Test
    void listsFaresCheapestFirstWithBaggageAllowance() throws Exception {
        mvc.perform(search("SGN", "HAN", inDays(3)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.outbound[0].fares[*].fareClass")
                        .value(contains("ECO", "DELUXE", "SKYBOSS", "BUSINESS")))
                .andExpect(jsonPath("$.outbound[0].lowestFare").isNumber())
                .andExpect(jsonPath("$.outbound[0].fares[0].bookingClass").value("E"))
                .andExpect(jsonPath("$.outbound[0].fares[0].carryOn.weightKg").value(7))
                .andExpect(jsonPath("$.outbound[0].fares[0].checkedBaggage.weightKg").value(0))
                .andExpect(jsonPath("$.outbound[0].fares[3].cabinClass").value("BUSINESS"))
                .andExpect(jsonPath("$.outbound[0].fares[3].checkedBaggage.weightKg").value(40))
                .andExpect(jsonPath("$.outbound[0].fares[3].refundable").value(true));
    }

    @Test
    void lowSeatFlightOnlyOffersItsRemainingFareClass() throws Exception {
        mvc.perform(search("SGN", "HAN", inDays(3)))
                .andExpect(jsonPath("$.outbound[?(@.flightCode == 'VNA9001')].fares[*].fareClass")
                        .value(contains("ECONOMY_LITE")))
                .andExpect(jsonPath("$.outbound[?(@.flightCode == 'VNA9001')].fares[0].availableSeats")
                        .value(contains(1)));
    }

    @Test
    void airportCodesAreCaseInsensitive() throws Exception {
        mvc.perform(search("sgn", "han", inDays(3)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.outbound.length()").value(5));
    }

    @Test
    void excludesFlightsWithTooFewSeats() throws Exception {
        mvc.perform(search("SGN", "HAN", inDays(3)).param("passengers", "2"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.outbound[*].flightCode").value(not(hasItem("VNA9001"))))
                .andExpect(jsonPath("$.outbound[*].flightCode").value(hasItem("VJ9002")))
                .andExpect(jsonPath("$.outbound[*].fares[*].availableSeats").value(everyItem(greaterThanOrEqualTo(2))));
    }

    @Test
    @Transactional
    void excludesCancelledFlightsButKeepsDelayedOnes() throws Exception {
        setStatus("VJ121", 3, "CANCELLED");
        setStatus("VNA201", 3, "DELAYED");

        mvc.perform(search("SGN", "HAN", inDays(3)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.outbound[*].flightCode").value(not(hasItem("VJ121"))))
                .andExpect(jsonPath("$.outbound[0].flightCode").value("VNA201"))
                .andExpect(jsonPath("$.outbound[0].status").value("DELAYED"))
                .andExpect(jsonPath("$.outbound[1].status").value("SCHEDULED"));
    }

    @Test
    @Transactional
    void excludesFlightsNoLongerOpenForSale() throws Exception {
        for (String status : new String[] {"BOARDING", "DEPARTED", "ARRIVED", "DIVERTED"}) {
            setStatus("VJ121", 3, status);
            mvc.perform(search("SGN", "HAN", inDays(3)))
                    .andExpect(jsonPath("$.outbound[*].flightCode").value(not(hasItem("VJ121"))));
        }
    }

    private void setStatus(String flightCode, int days, String status) {
        int updated = jdbc.update("""
                UPDATE flights SET status = ?
                WHERE flight_code = ?
                  AND (departure_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date = ?::date
                """, status, flightCode, inDays(days));
        if (updated != 1) {
            throw new IllegalStateException("Expected 1 flight " + flightCode + ", updated " + updated);
        }
    }

    @Test
    void excludesSoldOutFlights() throws Exception {
        mvc.perform(search("HAN", "SGN", inDays(3)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.outbound[*].flightCode").value(not(hasItem("VNA9005"))));
    }

    @Test
    void roundTripReturnsReverseRouteOnReturnDate() throws Exception {
        mvc.perform(search("SGN", "HAN", inDays(3)).param("tripType", "ROUND_TRIP").param("returnDate", inDays(5)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.tripType").value("ROUND_TRIP"))
                .andExpect(jsonPath("$.outbound.length()").value(5))
                .andExpect(jsonPath("$.inbound[*].flightCode").value(contains("VNA210", "VJ124")))
                .andExpect(jsonPath("$.inbound[0].origin").value("HAN"))
                .andExpect(jsonPath("$.inbound[0].departureAt").value(startsWith(inDays(5))));
    }

    @Test
    void noFlightsGivesEmptyList() throws Exception {
        mvc.perform(search("SGN", "DLI", inDays(3)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.outbound.length()").value(0));
    }

    @Test
    void roundTripWithoutReturnDateIs400() throws Exception {
        mvc.perform(search("SGN", "HAN", inDays(3)).param("tripType", "ROUND_TRIP"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("VALIDATION_FAILED"))
                .andExpect(jsonPath("$.errors.returnDatePresent").exists());
    }

    @Test
    void returnBeforeDepartureIs400() throws Exception {
        mvc.perform(search("SGN", "HAN", inDays(5)).param("tripType", "ROUND_TRIP").param("returnDate", inDays(3)))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.returnDateAfterDeparture").exists());
    }

    @Test
    void returnDateOnOneWayIs400() throws Exception {
        mvc.perform(search("SGN", "HAN", inDays(3)).param("returnDate", inDays(5)))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.returnDateOnlyForRoundTrip").exists());
    }

    @Test
    void sameOriginAndDestinationIs400() throws Exception {
        mvc.perform(search("SGN", "SGN", inDays(3)))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.destinationDifferent").exists());
    }

    @Test
    void pastDateIs400() throws Exception {
        mvc.perform(search("SGN", "HAN", inDays(-1)))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.departureDateNotPast").exists());
    }

    @Test
    void invalidInputIs400() throws Exception {
        mvc.perform(get(URL).param("origin", "SG1").param("destination", "HAN"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.origin").exists())
                .andExpect(jsonPath("$.errors.departureDate").exists());

        mvc.perform(search("SGN", "HAN", "01/01/2027"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.departureDate").exists());

        mvc.perform(search("SGN", "HAN", inDays(3)).param("tripType", "SINGLE"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.tripType").value("has an invalid value: SINGLE"));

        mvc.perform(search("SGN", "HAN", inDays(3)).param("passengers", "10"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.passengers").exists());
    }
}
