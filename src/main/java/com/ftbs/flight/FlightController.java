package com.ftbs.flight;

import com.ftbs.common.web.ApiPaths;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping(ApiPaths.V1 + "/flights")
public class FlightController {

    private final FlightSearchService searchService;

    public FlightController(FlightSearchService searchService) {
        this.searchService = searchService;
    }

    @GetMapping("/search")
    public FlightSearchResponse search(@Valid FlightSearchRequest request) {
        return searchService.search(request);
    }
}
