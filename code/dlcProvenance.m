function [P, F] = dlcProvenance(roots, varargin)
%DLCPROVENANCE  Which DeepLabCut model (project, iteration, number of
%training frames) produced each analysed video file - for the Methods.
%
%   [P, F] = dlcProvenance({'G:\Khaled\Tadpole-Grp-2-Khaled-2026-01-26', 'G:\Khaled-DLC'})
%   [P, F] = dlcProvenance(roots, 'Out', 'G:\Tadpoles\check\dlc_provenance.xlsx')
%
%   P: every trained model found (project, iteration, snapshot, saved,
%      training frames of that iteration).
%   F: every analysed file (*DLC_*snapshot*.h5, unfiltered), with its date
%      and the model that fits: same project name and snapshot, the latest
%      one saved before the file was analysed. 'ambiguous' = more than one
%      project copy fits; 'no model' = no saved snapshot of that name is
%      older than the file.
%   File dates in copied folders may be the copy date, not the analysis date.
    p = inputParser; p.addParameter('Out', ''); p.parse(varargin{:}); opt = p.Results;
    if ischar(roots), roots = {roots}; end
    % ---- trained models -------------------------------------------------------
    rowsP = {};
    for r = 1:numel(roots)
        S = dir(fullfile(roots{r}, '**', 'snapshot-*.pt'));
        S = [S; dir(fullfile(roots{r}, '**', 'snapshot-*.index'))]; %#ok<AGROW>   % older TensorFlow models
        for k = 1:numel(S)
            fo = strrep(S(k).folder, '\', '/');
            it = regexp(fo, 'iteration-(\d+)', 'tokens', 'once');
            if isempty(it), continue; end
            projDir = regexprep(fo, '/dlc-models[^/]*/.*$', '');
            [~, sn] = fileparts(S(k).name); sn = regexprep(sn, '^snapshot-', '');
            task = regexp(fo, '/([^/]+)-trainset\d+shuffle(\d+)', 'tokens', 'once');
            if isempty(task), continue; end
            nTrain = trainFrames(projDir, str2double(it{1}));
            rowsP(end + 1, :) = {projDir, str2double(it{1}), sn, task{1}, str2double(task{2}), ...
                                 datestr(S(k).datenum, 'yyyy-mm-dd HH:MM'), S(k).datenum, nTrain}; %#ok<AGROW>
        end
    end
    vnP = {'project', 'iteration', 'snapshot', 'task', 'shuffle', 'saved', 'savedNum', 'trainingFrames'};
    if isempty(rowsP), rowsP = cell(0, numel(vnP)); end
    P = cell2table(rowsP, 'VariableNames', vnP);
    P = sortrows(P, {'project', 'savedNum'});
    fprintf('\n=== TRAINED MODELS ===\n'); disp(P(:, setdiff(vnP, {'savedNum'}, 'stable')))
    % ---- analysed files --------------------------------------------------------
    rowsF = {};
    for r = 1:numel(roots)
        A = dir(fullfile(roots{r}, '**', '*DLC_*snapshot*.h5'));
        A = A(~contains({A.name}, '_filtered'));
        for k = 1:numel(A)
            tok = regexp(A(k).name, '^(.*?)DLC_[A-Za-z0-9]+_(.+?)shuffle(\d+)_snapshot_([^_]+)_(\w+?)\.h5$', 'tokens', 'once');
            if isempty(tok), continue; end
            [video, task, shuf, sn, trk] = deal(tok{:});
            m = find(strcmp(P.task, task) & P.shuffle == str2double(shuf) & strcmp(P.snapshot, sn) & P.savedNum <= A(k).datenum);
            if isempty(m)
                fit = 'no model'; itS = NaN; nT = NaN; proj = '';
            else
                % latest fitting model per project copy
                [up, ~, g] = unique(P.project(m));
                best = arrayfun(@(q) m(find(g == q, 1, 'last')), 1:numel(up));
                its = P.iteration(best);
                if numel(unique(its)) > 1, fit = 'ambiguous'; else, fit = 'ok'; end
                b = best(end); itS = P.iteration(b); nT = P.trainingFrames(b); proj = P.project{b};
            end
            rowsF(end + 1, :) = {A(k).folder, video, sn, trk, datestr(A(k).datenum, 'yyyy-mm-dd HH:MM'), ...
                                 itS, nT, fit, proj}; %#ok<AGROW>
        end
    end
    vnF = {'folder', 'video', 'snapshot', 'tracker', 'analysed', 'iteration', 'trainingFrames', 'fit', 'modelProject'};
    if isempty(rowsF), rowsF = cell(0, numel(vnF)); end
    F = cell2table(rowsF, 'VariableNames', vnF);
    F = sortrows(F, {'folder', 'video'});
    fprintf('\n=== ANALYSED FILES (per folder) ===\n');
    [uf, ~, gf] = unique(F.folder);
    for q = 1:numel(uf)
        Fi = F(gf == q, :);
        fprintf('\n%s\n', uf{q});
        for k = 1:height(Fi)
            fprintf('  %s  %-12s it-%s (%s frames) %-9s %s\n', Fi.analysed{k}, [Fi.snapshot{k} '_' Fi.tracker{k}], ...
                    num2str(Fi.iteration(k)), num2str(Fi.trainingFrames(k)), Fi.fit{k}, Fi.video{k});
        end
    end
    if ~isempty(opt.Out)
        try
            writetable(P(:, setdiff(vnP, {'savedNum'}, 'stable')), opt.Out, 'Sheet', 'models');
            writetable(F, opt.Out, 'Sheet', 'analysed files');
            fprintf('\nSaved %s\n', opt.Out);
        catch err, fprintf('Could not save: %s\n', err.message);
        end
    end
end


function n = trainFrames(projDir, it)
% labelled frames in that iteration's training set (CollectedData_*.csv rows)
    n = NaN;
    C = dir(fullfile(projDir, 'training-datasets', sprintf('iteration-%d', it), '**', 'CollectedData_*.csv'));
    if isempty(C), return; end
    L = regexp(strtrim(fileread(fullfile(C(1).folder, C(1).name))), '\r?\n', 'split');
    first = cellfun(@(s) strtok(s, ','), L, 'UniformOutput', false);
    n = sum(~ismember(lower(first), {'scorer', 'individuals', 'bodyparts', 'coords'}));
end
