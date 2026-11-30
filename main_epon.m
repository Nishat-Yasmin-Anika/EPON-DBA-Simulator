%MAIN_EPON Full thesis simulation run.
%
% This script runs fixed-cycle EPON DBA simulations for:
%   - symmetric and asymmetric Poisson traffic
%   - 4 DBA service rules
%   - offered load rho = 0.1:0.1:0.9
%   - 5 random seeds
%
% Output:
%   results/summary_results.csv
%   results/figures/*.png

clear; clc;

P = params_epon('full');

if ~exist(P.output_dir, 'dir')
    mkdir(P.output_dir);
end
if ~exist(P.figure_dir, 'dir')
    mkdir(P.figure_dir);
end

fprintf('EPON DBA full thesis simulation\n');
fprintf('N = %d ONUs, T_cycle = %.1f us, W_max = %.3f us\n', ...
    P.N, P.T_cycle_us, P.W_max_us);
fprintf('Cycles = %d, warmup = %d, seeds = %d\n', ...
    P.num_cycles, P.warmup_cycles, numel(P.seeds));
fprintf('Load points = %d: %s\n\n', numel(P.load_values), mat2str(P.load_values));

if numel(P.load_values) < 5
    warning('Only %d load points. Curves may look like straight line segments. Use 0.1:0.1:0.9 or finer for final thesis figures.', numel(P.load_values));
end

summaries = {};
rawResults = {};
summaryIdx = 0;
rawIdx = 0;

tic;
for tcIdx = 1:numel(P.traffic_cases)
    traffic_case = P.traffic_cases{tcIdx};

    for algIdx = 1:numel(P.algorithms)
        alg = P.algorithms{algIdx};

        for rIdx = 1:numel(P.load_values)
            rho = P.load_values(rIdx);

            seedResults = cell(1, numel(P.seeds));
            for sIdx = 1:numel(P.seeds)
                seed = P.seeds(sIdx);
                fprintf('Running: traffic=%s, alg=%s, rho=%.1f, seed=%d\n', ...
                    traffic_case, alg, rho, seed);

                res = run_epon_simulator(P, alg, rho, traffic_case, seed);
                seedResults{sIdx} = res;

                rawIdx = rawIdx + 1;
                rawResults{rawIdx} = res;
            end

            summaryIdx = summaryIdx + 1;
            summaries{summaryIdx} = average_seed_results(seedResults);
        end
    end
end
elapsed = toc;

T = make_result_tables(summaries, P);
save(fullfile(P.output_dir, 'raw_results_v73.mat'), 'rawResults', 'summaries', 'P', 'T', '-v7.3');
plot_results(T, summaries, P);

fprintf('\nSimulation complete in %.2f seconds.\n', elapsed);
fprintf('CSV saved to: %s\n', fullfile(P.output_dir, 'summary_results.csv'));
fprintf('Figures saved to: %s\n', P.figure_dir);
fprintf('Extra visuals include semilog-y plots, heat maps, saturation maps, and radar performance profile.\n');
