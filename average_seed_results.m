function s = average_seed_results(seedResults)
%AVERAGE_SEED_RESULTS Reconstructed helper for the supplied simulation drivers.
% Equal weight per seed; NaNs omitted. Saturation follows mean growth ratio > 2.
    assert(iscell(seedResults) && ~isempty(seedResults), 'Expected nonempty seed cell array.');
    first = seedResults{1};
    s.algorithm_name = first.algorithm_name;
    s.traffic_case = first.traffic_case;
    s.rho = first.rho;
    fields = {'avg_delay_us','p95_delay_us','avg_throughput_packets_per_cycle', ...
        'avg_throughput_Mbps','avg_scheduled_utilization','avg_actual_utilization', ...
        'avg_wasted_window_us','avg_queue_length_total','jain_satisfaction_fairness', ...
        'avg_delay_per_onu_us','queue_growth_ratio'};
    for k = 1:numel(seedResults)
        r = seedResults{k};
        assert(strcmp(r.algorithm_name,s.algorithm_name) && strcmp(r.traffic_case,s.traffic_case) && abs(r.rho-s.rho)<1e-12, 'Mixed experiment conditions.');
    end
    for j = 1:numel(fields)
        f = fields{j};
        x = cellfun(@(r) reshape(r.(f),1,[]), seedResults, 'UniformOutput',false);
        s.(f) = mean(vertcat(x{:}),1,'omitnan');
    end
    s.is_saturated = s.queue_growth_ratio > 2;
    s.saturated_seed_fraction = mean(cellfun(@(r) double(r.is_saturated),seedResults));
    s.n_seeds = numel(seedResults);
end
