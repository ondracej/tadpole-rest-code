function pxmm = sessionPxPerMm(src, name)
%SESSIONPXPERMM  Scale (px per mm) in the plane of the jar bottom, where the
%animals swim, for one session.
%
%   pxmm = sessionPxPerMm('G:\...\Results\<session>')          % results folder
%   pxmm = sessionPxPerMm(xls61, '6-1_20190723_11-09')         % sheet + session name
%
%   Reference (camera setting A, 6-1 22 Jul 17-10): 4.97 px/mm from the grid
%   under the jar bottom; confirmed by the 62-mm moulded ring on the bottom
%   (4.955 and 4.948 px/mm, Dec 2026).
%   Other camera settings: from the clicked jar rim (jar_outer.mat, jarMeasure).
%   The rim is nearer the camera than the bottom, so it changes size more
%   than the bottom when the camera moves: bottom change = K x rim change.
%   K = 0.54, fitted to the 62-mm ring clicked at three other camera
%   positions (Dec 2026; ring px/mm vs this formula):
%     6-1 24 Jul 19-17 (B)   5.035 vs 5.045
%     10-4 31 Jul 15-27 (B)  5.026 vs 5.060
%     3-1 5 Aug 17-42 (C)    5.122 vs 5.135      -> all within 0.7%
%   (pure perspective would give K = 0.71, which overestimated by ~1%)
    REF_PX  = 4.97;      % px/mm at the bottom, reference session (grid; ring 4.95)
    REF_R   = 308.3;     % rim radius of the reference session, px
    K       = 0.54;      % bottom change per rim change (fit to the ring checks)
    if nargin >= 2 && ~isempty(name)
        T = readtable(src, 'TextType', 'char');
        k = find(strcmp(T.name, name), 1);
        if isempty(k), error('sessionPxPerMm:name', 'No session %s in %s.', name, src); end
        folder = T.outFolder{k};
    else
        folder = src;
    end
    f = fullfile(folder, 'jar_outer.mat');
    if ~exist(f, 'file')
        error('sessionPxPerMm:none', 'No jar_outer.mat in %s: run jarMeasure on its sheet first.', folder);
    end
    L = load(f); r = L.circle(3);
    pxmm = REF_PX * (1 + K * (r / REF_R - 1));
    [~, s] = fileparts(regexprep(folder, '[\\/]$', ''));
    fprintf('%s: rim radius %.1f px (%+.1f%% vs reference) -> %.3f px/mm at the bottom\n', ...
            s, r, 100 * (r / REF_R - 1), pxmm);
end
