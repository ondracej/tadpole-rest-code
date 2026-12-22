function S = jarScale(refRoi, refPxPerMm, targets)
%JARSCALE  Pixels per mm for every session from the size of the jar: the
%jar is the same in all recordings, so its outer edge is a ruler. Uses
%jar_outer.mat (jarMeasure: clicked outer edge) where present, otherwise
%the drawn analysis circle (roi.mat, marked * - only if drawn on the same
%feature everywhere). The real jar radius comes from one session whose
%scale was measured with the grid (calibrateGrid).
%
%   S = jarScale('G:\...\Results\<calibrated session>\roi.mat', 4.97, ...
%                'G:\Tadpoles\5Tadpoles_Grp2\5Tadpoles_Grp2_sessions.xlsx')
%
%   refRoi      results folder (or jar_outer.mat / roi.mat) of a session of
%               the calibrated setup
%   refPxPerMm  the grid calibration of that setup (e.g. 4.97)
%   targets     a sessions sheet (.xlsx: uses name and outFolder), or a
%               cell list of results folders
%   Output S: session, radius px, px/mm, and the ratio to the reference.
%   Use the px/mm as 'PxPerMm' (with 'RestSpeedMm', 2.5) for that session.
%   The circle must be drawn on the same feature of the jar (e.g. the
%   inner wall) in every setup; the printed radii show if one stands out.
    [r0, src0] = roiRadius(refRoi);
    if src0 == 2, fprintf('Reference from the drawn analysis circle (roi.mat): measure it with jarMeasure for a reliable scale.\n'); end
    rMm = r0 / refPxPerMm;
    fprintf('Reference circle radius %.1f px at %.3f px/mm -> jar radius %.2f mm (diameter %.1f mm)\n', ...
            r0, refPxPerMm, rMm, 2 * rMm);
    if ischar(targets) || isstring(targets)
        T = readtable(char(targets), 'TextType', 'char');
        names = T.name; folders = T.outFolder;
    else
        folders = targets; names = cell(size(folders));
        for k = 1:numel(folders), [~, names{k}] = fileparts(regexprep(folders{k}, '[\\/]$', '')); end
    end
    n = numel(folders); r = nan(n, 1); src = zeros(n, 1);
    for k = 1:n
        try, [r(k), src(k)] = roiRadius(folders{k}); catch, end
    end
    pxmm = r / rMm;
    srcTxt = repmat({''}, n, 1); srcTxt(src == 1) = {'outer edge'}; srcTxt(src == 2) = {'drawn circle *'};
    S = table(names(:), r, round(pxmm, 3), round(r / r0, 3), srcTxt, ...
              'VariableNames', {'session', 'radiusPx', 'pxPerMm', 'vsReference', 'from'});
    disp(S)
    if any(src == 2), fprintf('  * not measured with jarMeasure: only valid if drawn on the outer edge.\n'); end
    if any(isnan(r)), fprintf('  (no roi.mat yet for: %s)\n', strjoin(names(isnan(r)), ', ')); end
end


function [r, src] = roiRadius(f)
% src 1 = jar_outer.mat (outer edge), 2 = roi.mat (drawn analysis circle)
    f = char(f);
    if exist(f, 'dir')
        if exist(fullfile(f, 'jar_outer.mat'), 'file'), f = fullfile(f, 'jar_outer.mat');
        else, f = fullfile(f, 'roi.mat'); end
    end
    tmp = load(f);
    if isfield(tmp, 'circle'), r = tmp.circle(3); src = 1; else, r = tmp.roi(3); src = 2; end
end
