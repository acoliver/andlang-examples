# Shared by the FCB host tests: the kernel's file transfer functions and the
# adapters they need. Source it after defining extract_functions and
# kernel_source. The harness supplies disk_read_lba and far_copy_to_seg for
# loads, disk_read_lba, disk_write_lba and far_copy_from_seg for stores. The
# kernel's 16-bit arithmetic wraps, so the functions stay @unchecked.

transfer_common='fcb_fit_count fcb_fit_trims fcb_store_rr fcb_sequential_position fcb_set_sequential fcb_random_position unpack skip_clusters find_cluster next_sector buffer_sector sector_run fcb_setup first_piece fcb_set_cluster fcb_get_size'
transfer_load='fcb_piece_out read_partial disk_read_far load_sectors load_device zero_far fcb_load fcb_read_seq_far fcb_read_random_far fcb_read_block_far'
transfer_store='fcb_piece_in mark_fat_dirty release_chain allocate write_partial disk_write_far store_device fcb_set_size store_eof fcb_store fcb_write_seq_far fcb_write_random_far fcb_write_block_far'

# transfer_functions load|store|both [FUNCTION_TO_OMIT...]
transfer_functions() {
    case $1 in
        load) names="$transfer_common $transfer_load" ;;
        store) names="$transfer_common $transfer_store" ;;
        both) names="$transfer_common $transfer_load $transfer_store" ;;
    esac
    shift
    for omit in "$@"; do names=$(printf '%s\n' $names | grep -vx "$omit"); done
    for struct in Transfer Request; do
        awk -v s="$struct" '$0 ~ "^struct " s " " { p=1 } p { print } p && /^}/ { exit }' "$kernel_source"
    done
    # shellcheck disable=SC2086
    extract_functions "$kernel_source" $names \
        | sed -e 's/std\.x86\.far_copy_from_seg(/far_copy_from_seg(/g' -e 's/std\.x86\.far_copy_to_seg(/far_copy_to_seg(/g' \
              -e 's/DTASTAGE\.as_ptr()/DTASTAGE.as_mut_ptr()/g' \
        | awk '/^fn / { print "@unchecked" } { print }'
}

# transfer_disk_runs read|write...: DREAD and DWRITE, one sector at a time.
transfer_disk_runs() {
    for op in "$@"; do
        cat <<RUN
@unchecked
fn disk_${op}_run(drv: u8, lba: u16, count: u8, buf: *mut u8) -> (u8, u8) {
    unsafe {
        var done: u8 = 0
        while done < count {
            const st = disk_${op}_lba(drv, lba + done as! u16, 1, buf.offset(((done as! u16) << 9) as! isize))
            if st != 0 { return (st, done) }
            done = done + 1
        }
        (0, done)
    }
}
RUN
    done
}
