# The host adapters supply their own Dpb type and use the kernel drive table.
/^copy struct Drive {/,/^}; 4]/p
/^fn drive_slot(/,/^}/p
/^fn drive_dirty(/,/^}/p
/^fn set_fat_dirty(/,/^}/p
