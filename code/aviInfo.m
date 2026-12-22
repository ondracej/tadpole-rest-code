function [n, fps] = aviInfo(file)
%AVIINFO  Frame count and frame rate straight from an AVI file's header,
%without VideoReader (which can take very long, or stall, counting the
%frames of a multi-GB file). n = NaN if the header gives nothing.
%Uses the main header (avih) and, for files over 1 GB (OpenDML), the
%extended header (dmlh), whose count covers the whole file.
    n = NaN; fps = NaN;
    fid = fopen(file, 'r');
    if fid < 0, return; end
    d = fread(fid, 65536, '*uint8')'; fclose(fid);
    if numel(d) < 64 || ~strcmp(char(d(1:4)), 'RIFF'), return; end
    i = strfind(char(d), 'avih');
    if ~isempty(i) && i(1) + 27 <= numel(d)
        h = double(typecast(d(i(1) + 8:i(1) + 27), 'uint32'));
        if h(1) > 0, fps = 1e6 / h(1); end
        n = h(5);
    end
    j = strfind(char(d), 'dmlh');
    if ~isempty(j) && j(1) + 11 <= numel(d)
        m = double(typecast(d(j(1) + 8:j(1) + 11), 'uint32'));
        if m > 0, n = max([n, m], [], 'omitnan'); end
    end
    if n == 0, n = NaN; end
end
