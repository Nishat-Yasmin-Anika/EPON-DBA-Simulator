%RUN_EXTRA_CYCLE_SENSITIVITY Robustness test: fixed-cycle length sensitivity.
%
% Tests whether conclusions depend strongly on choosing T_cycle = 2 ms.
% Output:
%   extra_results/cycle_sensitivity/cycle_sensitivity_seed_level.csv
%   extra_results/cycle_sensitivity/cycle_sensitivity_summary.csv

clear; clc;
P0 = params_epon('full');

useFullCycles = false;
if useFullCycles
    num_cycles = P0.num_cycles; warmup_cycles = P0.warmup_cycles;
else
    num_cycles = 5000; warmup_cycles = 500;
end

T_cycle_values = [1000 2000 5000];      % microseconds
loads = [0.4 0.5 0.7 0.9];
algorithms = {'fixed','limited','demand_proportional','excess'};
seeds = P0.seeds;
A = 4;                                  % current strong asymmetry baseline
traffic_model = 'poisson';

outDir = fullfile('extra_results','cycle_sensitivity');
if ~exist(outDir,'dir'), mkdir(outDir); end

nTotal = numel(T_cycle_values)*numel(loads)*numel(algorithms)*numel(seeds);
runCount = 0; rows = []; tStart = tic;

fprintf('Extra robustness: cycle-time sensitivity\n');
fprintf('Runs = %d, cycles/run = %d, warmup = %d\n', nTotal, num_cycles, warmup_cycles);

for cIdx = 1:numel(T_cycle_values)
    P = P0;
    P.T_cycle_us = T_cycle_values(cIdx);
    P.T_data_us = P.T_cycle_us - P.N * P.T_guard_us;
    P.W_max_us = P.T_data_us / P.N;
    P.packet_bits = P.T_pkt_us * 1e-6 * P.R_up_bps;
    opts.num_cycles = num_cycles;
    opts.warmup_cycles = warmup_cycles;

    load_weight = extra_build_load_weight(P.N, A);

    for algIdx = 1:numel(algorithms)
        alg = algorithms{algIdx};
        for rIdx = 1:numel(loads)
            rho = loads(rIdx);
            for sIdx = 1:numel(seeds)
                seed = seeds(sIdx);
                runCount = runCount + 1;
                fprintf('[%d/%d] Tcycle=%dus alg=%s rho=%.2f seed=%d\n', runCount, nTotal, P.T_cycle_us, alg, rho, seed);
                res = extra_run_epon_simulator_custom(P, alg, rho, load_weight, seed, traffic_model, opts);
                rows = [rows; make_row(P.T_cycle_us, P.W_max_us, alg, rho, seed, traffic_model, res)]; %#ok<AGROW>
                if mod(runCount, 20) == 0
                    elapsed = toc(tStart); eta = elapsed/runCount*(nTotal-runCount);
                    fprintf('Elapsed %.1f min | ETA %.1f min\n', elapsed/60, eta/60);
                end
            end
        end
    end
end

T = struct2table(rows);
writetable(T, fullfile(outDir,'cycle_sensitivity_seed_level.csv'));
metricVars = {'avgDelay_ms','p95Delay_ms','p99Delay_ms','throughput_Mbps','actualUtil', ...
              'fairness','avgQueue','growthRatio','saturated','wastedPctData'};
S = extra_summarize_seed_table(T, {'T_cycle_us','W_max_us','algorithm','rho','trafficModel'}, metricVars);
writetable(S, fullfile(outDir,'cycle_sensitivity_summary.csv'));

fprintf('Cycle sensitivity complete in %.1f min. Results: %s\n', toc(tStart)/60, outDir);

function row = make_row(Tcycle, Wmax, alg, rho, seed, traffic_model, res)
    row.T_cycle_us = Tcycle;
    row.W_max_us = Wmax;
    row.algorithm = string(alg);
    row.rho = rho;
    row.seed = seed;
    row.trafficModel = string(traffic_model);
    row.avgDelay_ms = res.avg_delay_us/1000;
    row.p95Delay_ms = res.p95_delay_us/1000;
    row.p99Delay_ms = res.p99_delay_us/1000;
    row.throughput_Mbps = res.avg_throughput_Mbps;
    row.actualUtil = res.avg_actual_utilization;
    row.scheduledUtil = res.avg_scheduled_utilization;
    row.fairness = res.jain_satisfaction_fairness;
    row.avgQueue = res.avg_queue_length_total;
    row.growthRatio = res.queue_growth_ratio;
    row.saturated = double(res.is_saturated);
    row.wasted_us = res.avg_wasted_window_us;
    row.wastedPctData = res.wasted_pct_data;
end
