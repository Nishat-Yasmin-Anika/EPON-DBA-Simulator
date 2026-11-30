function T = make_result_tables(summaries, P)
%MAKE_RESULT_TABLES Convert summary structs/cells to a MATLAB table and save CSV.

    n = numel(summaries);
    alg = cell(n,1);
    traffic = cell(n,1);
    rho = zeros(n,1);
    avgDelay_ms = zeros(n,1);
    p95Delay_ms = zeros(n,1);
    throughput_Mbps = zeros(n,1);
    actualUtil = zeros(n,1);
    scheduledUtil = zeros(n,1);
    fairness = zeros(n,1);
    avgQueue = zeros(n,1);
    wasted_us = zeros(n,1);
    growthRatio = zeros(n,1);
    saturated = false(n,1);

    for i = 1:n
        s = get_summary(summaries, i);
        alg{i} = s.algorithm_name;
        traffic{i} = s.traffic_case;
        rho(i) = s.rho;
        avgDelay_ms(i) = s.avg_delay_us / 1000;
        p95Delay_ms(i) = s.p95_delay_us / 1000;
        throughput_Mbps(i) = s.avg_throughput_Mbps;
        actualUtil(i) = s.avg_actual_utilization;
        scheduledUtil(i) = s.avg_scheduled_utilization;
        fairness(i) = s.jain_satisfaction_fairness;
        avgQueue(i) = s.avg_queue_length_total;
        wasted_us(i) = s.avg_wasted_window_us;
        growthRatio(i) = s.queue_growth_ratio;
        saturated(i) = s.is_saturated;
    end

    T = table(traffic, alg, rho, avgDelay_ms, p95Delay_ms, throughput_Mbps, ...
        actualUtil, scheduledUtil, fairness, avgQueue, wasted_us, growthRatio, saturated);

    if ~exist(P.output_dir, 'dir')
        mkdir(P.output_dir);
    end
    writetable(T, fullfile(P.output_dir, 'summary_results.csv'));
end

function s = get_summary(summaries, idx)
    if iscell(summaries)
        s = summaries{idx};
    else
        s = summaries(idx);
    end
end
