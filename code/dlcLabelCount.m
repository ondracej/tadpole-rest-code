function T = dlcLabelCount(labeledDir)
%DLCLABELCOUNT  Count the hand-labelled frames of a DeepLabCut project, for
%the Methods ("the network was trained on N frames from M videos").
%
%   T = dlcLabelCount('G:\...\<project>\labeled-data')
%   T = dlcLabelCount('G:\...\<project>')            % finds labeled-data itself
%
%   Per video folder: images (.png), labelled frames (rows of
%   CollectedData_*.csv), animals labelled per frame (median), body parts.
%   Also prints the training fraction from config.yaml if it is found.
    if exist(fullfile(labeledDir, 'labeled-data'), 'dir')
        proj = labeledDir; labeledDir = fullfile(labeledDir, 'labeled-data');
    else
        proj = fileparts(regexprep(labeledDir, '[\\/]$', ''));
    end
    D = dir(labeledDir); D = D([D.isdir] & ~startsWith({D.name}, '.'));
    D = D(~endsWith({D.name}, '_labeled'));             % skip the plotted copies
    rows = {};
    for k = 1:numel(D)
        f = fullfile(labeledDir, D(k).name);
        nPng = numel(dir(fullfile(f, '*.png')));
        C = dir(fullfile(f, 'CollectedData_*.csv'));
        nLab = NaN; perFrame = NaN; parts = '';
        if ~isempty(C)
            L = regexp(strtrim(fileread(fullfile(C(1).folder, C(1).name))), '\r?\n', 'split')';
            hdr = cellfun(@(s) strsplit(s, ',', 'CollapseDelimiters', false), L, 'UniformOutput', false);
            first = cellfun(@(c) c{1}, hdr, 'UniformOutput', false);
            isHdr = ismember(lower(first), {'scorer', 'individuals', 'bodyparts', 'coords'});
            iInd = find(strcmpi(first, 'individuals'), 1); iBp = find(strcmpi(first, 'bodyparts'), 1);
            data = hdr(~isHdr);
            nLab = numel(data);
            if ~isempty(iBp)
                bp = hdr{iBp}(2:end); bp = bp(~cellfun(@isempty, strtrim(bp)));
                parts = strjoin(unique(bp, 'stable'), ' ');
            end
            if ~isempty(iInd) && nLab > 0
                ind = hdr{iInd};
                n = zeros(nLab, 1);
                for r = 1:nLab
                    v = data{r};
                    nc = numel(v);
                    has = false(1, numel(ind));
                    for c = 2:min(nc, numel(ind)), has(c) = ~isempty(strtrim(v{c})); end
                    lab = ind(has); lab = lab(~cellfun(@isempty, strtrim(lab)));
                    n(r) = numel(unique(lab));
                end
                % the first data columns can be index columns (labeled-data, video, image)
                perFrame = median(n);
            end
        end
        rows(end + 1, :) = {D(k).name, nPng, nLab, perFrame, parts}; %#ok<AGROW>
    end
    if isempty(rows), error('dlcLabelCount:none', 'No video folders in %s', labeledDir); end
    T = cell2table(rows, 'VariableNames', {'video', 'images', 'labelledFrames', 'animalsPerFrame', 'bodyparts'});
    disp(T)
    nL = T.labelledFrames(isfinite(T.labelledFrames));
    fprintf('%d videos, %d labelled frames in total (%.1f per video, range %d-%d); %d images\n', ...
            height(T), sum(nL), mean(nL), min(nL), max(nL), sum(T.images));
    fprintf('Animals labelled per frame (median over videos): %.1f\n', median(T.animalsPerFrame, 'omitnan'));
    cfg = fullfile(proj, 'config.yaml');
    if exist(cfg, 'file')
        y = fileread(cfg);
        tf = regexp(y, 'TrainingFraction:\s*\n\s*-\s*([\d.]+)', 'tokens', 'once');
        it = regexp(y, 'iteration:\s*(\d+)', 'tokens', 'once');
        nt = regexp(y, 'default_net_type:\s*(\S+)', 'tokens', 'once');
        sc = regexp(y, 'scorer:\s*(\S+)', 'tokens', 'once');
        if ~isempty(tf), fprintf('config.yaml: training fraction %s', tf{1}); end
        if ~isempty(it), fprintf(', iteration %s', it{1}); end
        if ~isempty(nt), fprintf(', network %s', nt{1}); end
        if ~isempty(sc), fprintf(', labelled by "%s"', sc{1}); end
        fprintf('\n');
    end
end
