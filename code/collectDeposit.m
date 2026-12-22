function T = collectDeposit(root, varargin)
% COLLECTDEPOSIT  List (and optionally zip) the files for the data deposit (G-Node GIN).
%
%   T = collectDeposit(DATA_ROOT)                % dry run: list files, sizes, inventory .xlsx
%   T = collectDeposit(DATA_ROOT, 'Zip', true)   % also write one zip per package
%   T = collectDeposit(DATA_ROOT, 'CopyTo', 'D:\gin\tadpole-rest-data')   % copy into a GIN repository
%                                                % (same folder layout; the DeepLabCut project goes to models\)
%
% Collects the items marked "yes" in DATA_MANIFEST.xlsx, keeping the folder layout
% relative to DATA_ROOT (so that DATA_ROOT in runPaperAnalyses.m is the only setting a
% reader changes). Raw videos (.avi, .tif, ...) are left out, except the calibration image.
%
% Packages (one zip each):
%   results_<group>      [group]\Results\ (drift.mat, calibration, excluded areas,
%                        earphone outlines, events.mat ...), one zip per group
%   sessions_playback    session tables, video start lists, Playback.txt
%   scale_checks         check\ (jar_scale.xlsx, jar edges, cross-group tables), calibration image
%   sleap_h5             SLEAP analysis files (6-A proofread, 3-A, 10-C), earphoneZones.mat
%   dlc                  DeepLabCut outputs and start lists
%   blind_scores         final blind scores of 3-A (4 nights)
%   result_tables        sleap_*.xlsx, nightProfile, final_checks.xlsx, paperStructs.mat
%
%   dlc_model            DeepLabCut project used (iteration 2, snapshot 110): config.yaml,
%                        the model (snapshot-best-110.pt, pytorch_config.yaml, test\),
%                        labeled frames and the iteration-2 training set; zipped with
%                        paths relative to the folder that holds the project
%
%   sleap_models         trained SLEAP models in DATA_ROOT\models\ (centroid + centered instance)
%
% Options
%   'OutDir'  folder for the inventory and zips (default DATA_ROOT\deposit)
%   'Zip'     write the zips (default false)
%   'Groups'  group folders (default: the eight groups of the paper)
%   'Exclude' regular expression for paths left out (default: DoNotUse folders and DeepLabCut
%             outputs of other models or assembly methods: best-150, _el, _bx)
%   'CopyTo'  folder to copy the files into, keeping the layout (for GIN); '' = no copy
%   'DLCProject'  DeepLabCut project folder (default G:\Khaled\Tadpole-Grp-2-Khaled-2026-01-26;
%                 the two copies on the drive hold the same snapshot); '' to skip
%
% Output: table of files (Package, File, MB); also written to OutDir\deposit_inventory.xlsx
% (sheets 'files', 'packages', 'largest', 'not_found').

p = inputParser;
p.addParameter('OutDir', fullfile(root, 'deposit'));
p.addParameter('Zip', false);
p.addParameter('Groups', {'10Tadpoles_Grp2', '10Tadpoles_Grp5', '10Tadpoles_Grp4-Perturbation', ...
    '6Tadpoles_Grp1', '5Tadpoles_Grp1', '5Tadpoles_Grp2', '5Tadpoles_Grp4', '3Tadpoles_perturbation'});
p.addParameter('Exclude', '(DoNotUse|best-150|_el\.h5|_el_|_bx\.h5|_bx_)');
p.addParameter('CopyTo', '');
p.addParameter('DLCProject', 'G:\Khaled\Tadpole-Grp-2-Khaled-2026-01-26');
p.parse(varargin{:}); o = p.Results;
if root(end) ~= filesep, root = [root filesep]; end
if ~exist(o.OutDir, 'dir'), mkdir(o.OutDir); end

vidExt = {'.avi', '.mp4', '.mov', '.mkv', '.seq', '.mj2', '.tif', '.tiff'};
pkg = {}; fil = {}; byt = []; bas = {}; missing = {};

    function add(name, pattern, keepVideo, base)
        if nargin < 3, keepVideo = false; end
        if nargin < 4, base = root; end
        d = dir(fullfile(base, pattern));
        d = d(~[d.isdir]);
        if ~keepVideo && ~isempty(d)
            [~, ~, ext] = cellfun(@fileparts, {d.name}, 'UniformOutput', false);
            d = d(~ismember(lower(ext), vidExt));
        end
        if ~isempty(d) && ~isempty(o.Exclude)
            d = d(cellfun(@isempty, regexp(fullfile({d.folder}, {d.name}), o.Exclude, 'once')));
        end
        if isempty(d), missing{end+1, 1} = fullfile(base, pattern); return; end
        f = erase(fullfile({d.folder}, {d.name})', base);
        pkg = [pkg; repmat({name}, numel(f), 1)]; fil = [fil; f]; byt = [byt; [d.bytes]'];
        bas = [bas; repmat({base}, numel(f), 1)];
    end

G = o.Groups;
fprintf('Listing files under %s ...\n', root);
for k = 1:numel(G)
    g = G{k};
    add(['results_' g], [g '\Results\**\*']);
    add('sessions_playback', [g '\*sessions*.xlsx']);
    add('sessions_playback', [g '\**\*video_starts*.xlsx']);
    add('sessions_playback', [g '\**\Playback.txt']);
    add('result_tables', [g '\**\sleap_*.xlsx']);
    add('result_tables', [g '\nightProfile\*']);
end
add('scale_checks', 'check\**\*');
add('scale_checks', 'Tadpole_Calibration\TapoleArena_20mmCalibration_bottom_jar\Basler_acA1300-60gmNIR__23037905__20190807_155838544_0001.tiff', true);

add('sleap_h5', '6Tadpoles_Grp1\H5forAnalysis_11-09\**\*');
add('sleap_h5', '6Tadpoles_Grp1\H5_19-17\**\*');
add('sleap_h5', '3Tadpoles_perturbation\H5_11-20\**\*');
d3 = '3Tadpoles_perturbation\3Tadpoles_20190803_11-35\Videos\Dark\';
add('sleap_h5', [d3 'H5_thr0.1\**\*']);
add('sleap_h5', [d3 'H5_thr0.1_clean\**\*']);
add('sleap_h5', [d3 'earphoneZones.mat']);
add('sleap_h5', '10Tadpoles_Grp4-Perturbation\H5_20190731_15-27\**\*');

add('sleap_models', 'models\**\*', true);   % trained SLEAP models (centroid + centered instance)
add('dlc', 'DLC_h5_unfiltered\**\*');
add('dlc', 'DLC\5Tadpoles_Grp1_Grp3\**\*');
add('dlc', 'DLC\5Tadpoles_Grp1_Grp3_h5\**\*');
add('dlc', 'DLC\5Tadpoles_Grp2_Grp4\**\*');
add('dlc', 'DLC_h5_5-4\**\*');
add('dlc', 'DLC_h5_5-4*video_starts*.xlsx');

dS = 'PerturbationAnalysis\3Tadpole_FinalPerturbationAnalysis_JO\';
for s = {'0803_11-35', '0804_12-35', '0805_17-42', '0807_21-08'}
    add('blind_scores', [dS 'analysis_3T_' s{1} '_darkTest_radius\scoring_both_new_radius\score*.mat']);
end

if ~isempty(o.DLCProject)
    [pb, pn] = fileparts(o.DLCProject); pb = [pb filesep]; pn = [pn filesep];
    m = [pn 'dlc-models-pytorch\iteration-2\Tadpole-Grp-2Jan26-trainset95shuffle1\'];
    add('dlc_model', [pn 'config.yaml'], false, pb);
    add('dlc_model', [m 'train\snapshot-best-110.pt'], false, pb);
    add('dlc_model', [m 'train\pytorch_config.yaml'], false, pb);
    add('dlc_model', [m 'test\**\*'], false, pb);
    add('dlc_model', [pn 'labeled-data\**\*'], false, pb);
    add('dlc_model', [pn 'training-datasets\iteration-2\**\*'], false, pb);
end

add('result_tables', '6Tadpoles_Grp1\PaperFigures\final_checks.xlsx');
add('result_tables', '6Tadpoles_Grp1\paperStructs.mat');

% one copy of each file (first package wins)
[~, iu] = unique(strcat(bas, fil), 'stable'); pkg = pkg(iu); fil = fil(iu); byt = byt(iu); bas = bas(iu);
T = table(pkg, fil, byt / 2^20, bas, 'VariableNames', {'Package', 'File', 'MB', 'Root'});

% summary per package
[up, ~, ip] = unique(T.Package, 'stable');
P = table(up, accumarray(ip, 1), accumarray(ip, T.MB) / 1024, 'VariableNames', {'Package', 'Files', 'GB'});
fprintf('\n%-40s %8s %10s\n', 'Package', 'files', 'GB');
for k = 1:height(P), fprintf('%-40s %8d %10.2f\n', P.Package{k}, P.Files(k), P.GB(k)); end
fprintf('%-40s %8d %10.2f\n', 'TOTAL', height(T), sum(T.MB) / 1024);

% largest files (check that nothing unexpected is included)
[~, is] = sort(T.MB, 'descend'); L = T(is(1:min(15, end)), :);
fprintf('\nLargest files:\n'); for k = 1:height(L), fprintf('  %8.0f MB  %s\n', L.MB(k), L.File{k}); end

if ~isempty(missing)
    fprintf('\nNothing found for (check these by hand):\n'); fprintf('  %s\n', missing{:});
end

% size of the raw videos, for the data availability statement
vb = 0; nv = 0;
for k = 1:numel(G)
    for e = vidExt
        d = dir(fullfile(root, G{k}, '**', ['*' e{1}])); vb = vb + sum([d.bytes]); nv = nv + numel(d);
    end
end
fprintf('\nRaw videos (not deposited): %d files, %.0f GB\n', nv, vb / 2^30);

if isempty(missing), missing = {'(none)'}; end
xf = fullfile(o.OutDir, 'deposit_inventory.xlsx');
if exist(xf, 'file'), delete(xf); end
writetable(T, xf, 'Sheet', 'files');
writetable(P, xf, 'Sheet', 'packages');
writetable(L, xf, 'Sheet', 'largest');
writetable(table(missing, 'VariableNames', {'NotFound'}), xf, 'Sheet', 'not_found');
writetable(table(nv, vb / 2^30, 'VariableNames', {'VideoFiles', 'VideoGB'}), xf, 'Sheet', 'videos');
fprintf('Inventory: %s\n', xf);

if ~isempty(o.CopyTo)
    fprintf('Copying %d files (%.1f GB) to %s ...\n', height(T), sum(T.MB) / 1024, o.CopyTo);
    for k = 1:height(T)
        dst = T.File{k};
        if ~strcmp(T.Root{k}, root), dst = fullfile('models', dst); end   % DeepLabCut project
        dst = fullfile(o.CopyTo, dst);
        if ~exist(fileparts(dst), 'dir'), mkdir(fileparts(dst)); end
        copyfile(fullfile(T.Root{k}, T.File{k}), dst);
        if mod(k, 500) == 0, fprintf('  %d of %d\n', k, height(T)); end
    end
    fprintf('Done. Add datacite.yml, README.md and LICENSE to %s.\n', o.CopyTo);
end

if o.Zip
    for k = 1:height(P)
        z = fullfile(o.OutDir, [P.Package{k} '.zip']);
        fprintf('Zipping %s (%d files, %.2f GB) ...\n', P.Package{k}, P.Files(k), P.GB(k));
        ik = strcmp(T.Package, P.Package{k});
        zip(z, T.File(ik), T.Root{find(ik, 1)});
    end
    fprintf('Zips written to %s\n', o.OutDir);
end
end
