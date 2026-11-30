function load_weight = extra_build_load_weight(N, asymmetry_level)
%EXTRA_BUILD_LOAD_WEIGHT Build heavy/medium/light ONU traffic weights.
%
% asymmetry_level = 1 gives a symmetric-like pattern.
% Larger values increase the relative demand of ONU 1-4 and reduce ONU 11-16.
%
% For N=16:
%   ONU 1-4   heavy  weight = A
%   ONU 5-10  medium weight = 1
%   ONU 11-16 light  weight = 1/A
%
% The output is normalized to sum to 1.

    if nargin < 2
        asymmetry_level = 4;
    end
    A = max(asymmetry_level, 1);

    if N == 16
        load_weight = [A*ones(1,4), ones(1,6), (1/A)*ones(1,6)];
    else
        % Generic fallback: smoothly decreasing weights from heavy to light.
        load_weight = linspace(A, 1/A, N);
    end

    load_weight = load_weight / sum(load_weight);
end
