function P = params_epon(mode)
%PARAMS_EPON Simulation parameters for fixed-cycle EPON DBA study.
%
% Usage:
%   P = params_epon();          % full thesis run
%   P = params_epon('quick');   % small-scale test run
%
% This is a fixed-cycle MPCP-inspired model, NOT full IPACT interleaved
% polling. Full IPACT has adaptive/floating cycle timing and interleaved
% grants. This simulator intentionally fixes T_cycle to isolate grant-sizing
% rules under the same cycle capacity.

    if nargin < 1
        mode = 'full';
    end

    % -----------------------------
    % EPON physical/timing model
    % -----------------------------
    P.N = 16;                         % number of ONUs
    P.R_up_bps = 1e9;                 % upstream line rate, 1 Gbps
    P.T_cycle_us = 2000;              % fixed cycle time, microseconds
    P.T_guard_us = 5;                 % guard time per ONU, microseconds
    P.T_pkt_us = 12 + 0.576;          % packet + Ethernet overhead time

    % Propagation model: approx. 4.9 us/km one-way in fiber
    P.fiber_distance_km = 20;
    P.one_way_prop_us = 4.9 * P.fiber_distance_km;
    P.RTT_us = 2 * P.one_way_prop_us;

    % Available data window and fixed fair window
    P.T_data_us = P.T_cycle_us - P.N * P.T_guard_us;
    P.W_max_us = P.T_data_us / P.N;

    % Offered-load sweep.
    % Use 0.1:0.1:0.9 for the safe 14-day run.
    % If runtime is acceptable and smoother curves are needed, change to:
    % P.load_values = 0.1:0.05:0.95;
    P.load_values = 0.1:0.1:0.9;

    % Mandatory seed averaging for final curves
    P.seeds = 1:5;

    % Full thesis simulation length
    P.num_cycles = 10000;
    P.warmup_cycles = 1000;

    % Algorithms used in thesis
    P.algorithms = {'fixed','limited','demand_proportional','excess'};
    P.algorithm_labels = {'Fixed Equal Window','Limited Service','Demand-Proportional','Excess Redistribution'};
    P.traffic_cases = {'symmetric','asymmetric'};

    % Plot options
    P.generate_extra_visuals = true;  % semilog, heat maps, saturation maps, radar

    % Output folders
    P.output_dir = 'results';
    P.figure_dir = fullfile(P.output_dir, 'figures');

    % -----------------------------
    % Quick test overrides
    % -----------------------------
    if strcmpi(mode, 'quick')
        P.N = 4;
        P.T_data_us = P.T_cycle_us - P.N * P.T_guard_us;
        P.W_max_us = P.T_data_us / P.N;
        P.num_cycles = 300;
        P.warmup_cycles = 30;
        P.load_values = [0.3 0.7];
        P.seeds = 1:2;
        P.output_dir = 'results_quick';
        P.figure_dir = fullfile(P.output_dir, 'figures');
    end

    % Derived packet size in bits implied by packet transmission time
    P.packet_bits = P.T_pkt_us * 1e-6 * P.R_up_bps;
end
