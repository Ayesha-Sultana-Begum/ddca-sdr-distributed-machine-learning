function c = ddca3_checksum(vector)
% ddca3_checksum  Adler-32 of the vector's bytes (same checksum family as
% the two-node RF packet). Detects corruption; used as the model hash.

    bytes = double(typecast(double(vector(:))', 'uint8'));
    a = 1;
    b = 0;

    for k = 1:numel(bytes)
        a = mod(a + bytes(k), 65521);
        b = mod(b + a, 65521);
    end

    c = b * 65536 + a;
end
