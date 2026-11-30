%RUN_EXTRA_ASYMMETRY_SWEEP Robustness test: traffic asymmetry sweep.
%
% Purpose:
%   Shows whether the fixed/limited collapse is caused by one arbitrary
%   asymmetric traffic pattern or by the general service-cap effect.
%
% Output:
%   extra_results/asymmetry_sweep/asymmetry_sweep_seed_level.csv
%   extra_results/asymmetry_sweep/asymmetry_sweep_summary.csv

clear; clc;
P = params_epon('full');

% -----------------------------
% Safe defaults. Change useFullCycles=true if you want maximum precision.
% -----------------------------
useFullCycles = false;
if useFullCycles
    opts.num_cycles = P.num_cycles;
    opts.warmup_cycles = P.warmup_cycles;
else
    opts.num_cycles = 5000;
    opts.warmup_cycles = 500;
end

asymmetry_levels = [1 2 4 6 8 10];
loads = 0.1:0.1:0.9;
algorithms = {'fixed','limited','demand_proportional','excess'};
seeds = P.seeds;
traffic_model = 'poisson';

outDir = fullfile('extra_results','asymmetry_sweep');
if ~exist(outDir,'dir'), mkdir(outDir); end

nTotal = numel(asymmetry_levels)*numel(loads)*numel(algorithms)*numel(seeds);
runCount = 0;
tStart = tic;
rows = [];

fprintf('Extra robustness: asymmetry sweep\n');
fprintf('Runs = %d, cycles/run = %d, warmup = %d\n', nTotal, opts.num_cycles, opts.warmup_cycles);

for aIdx = 1:numel(asymmetry_levels)
    A = asymmetry_levels(aIdx);
    load_weight = extra_build_load_weight(P.N, A);

    for algIdx = 1:numel(algorithms)
        alg = algorithms{algIdx};
        for rIdx = 1:numel(loads)
            rho = loads(rIdx);
            for sIdx = 1:numel(seeds)
                seed = seeds(sIdx);
                runCount = runCount + 1;
                fprintf('[%d/%d] A=%.2f alg=%s rho=%.2f seed=%d\n', runCount, nTotal, A, alg, rho, seed);
                res = extra_run_epon_simulator_custom(P, alg, rho, load_weight, seed, traffic_model, opts);
                rows = [rows; make_row(A, alg, rho, seed, traffic_model, res)]; %#ok<AGROW>

                if mod(runCount, 20) == 0
                    elapsed = toc(tStart); eta = elapsed/runCount*(nTotal-runCount);
                    fprintf('Elapsed %.1f min | ETA %.1f min\n', elapsed/60, eta/60);
                end
            end
        end
    end
end

T = struct2table(rows);
writetable(T, fullfile(outDir,'asymmetry_sweep_seed_level.csv'));

metricVars = {'avgDelay_ms','p95Delay_ms','p99Delay_ms','maxDelay_ms','throughput_Mbps', ...
              'actualUtil','fairness','avgQueue','growthRatio','saturated','wastedPctData'};
S = extra_summarize_seed_table(T, {'asymmetryLevel','algorithm','rho','trafficModel'}, metricVars);
writetable(S, fullfile(outDir,'asymmetry_sweep_summary.csv'));

fprintf('Asymmetry sweep complete in %.1f min. Results: %s\n', toc(tStart)/60, outDir);

function row = make_row(A, alg, rho, seed, traffic_model, res)
    row.asymmetryLevel = A;
    row.algorithm = string(alg);
    row.rho = rho;
    row.seed = seed;
    row.trafficModel = string(traffic_model);
    row.avgDelay_ms = res.avg_delay_us/1000;
    row.p95Delay_ms = res.p95_delay_us/1000;
    row.p99Delay_ms = res.p99_delay_us/1000;
    row.maxDelay_ms = res.max_delay_us/1000;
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
