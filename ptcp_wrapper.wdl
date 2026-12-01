version 1.0

import "./wdl-common/wdl/structs.wdl"
import "./ptcp_structs.wdl"
import "./wdl-common/wdl/workflows/backend_configuration/backend_configuration.wdl" as BackendConfiguration
import "./main.wdl" as PTCP
import "./wdl-common/wdl/tasks/organize_outputs.wdl" as OrganizeOutputs

workflow ptcp_wrapper {
  input {
    # Wrapper inputs
    String batch_id
    Array[Sample] samples
    String? output_bucket

    # PTCP inputs
    IndexData reference_fasta

    File trgt_bed

    File paraphase_config_yaml
    File? paraphase_annotation_vcf

    String genome_version

    File ptcp_qc_bed
    File? pt_linear_regression

    String log_level = "INFO"

    # Backend configuration
    String backend
    String? zones
    String container_registry
    String? cpu_platform
  }

  String workflow_name = "ptcp"
  String workflow_version = "3.2.1"

  call BackendConfiguration.backend_configuration {
    input:
      backend = backend,
      zones = zones,
      container_registry = container_registry,
      default_container_registry = "dnastack",
      cpu_platform = cpu_platform
  }

  RuntimeAttributes runtime_attributes = backend_configuration.spot_runtime_attributes

  call create_sample_sheet {
    input:
      batch_id = batch_id,
      samples = samples,
      runtime_attributes = runtime_attributes
  }

  call PTCP.ptcp {
    input:
      sample_sheet = create_sample_sheet.sample_sheet,
      hifi_reads = create_sample_sheet.hifi_reads,
      fail_reads = create_sample_sheet.fail_reads,
      ref_fasta = reference_fasta.data,
      ref_index = reference_fasta.data_index,
      trgt_bed = trgt_bed,
      paraphase_config_yaml = paraphase_config_yaml,
      paraphase_annotation_vcf = paraphase_annotation_vcf,
      genome_version = genome_version,
      ptcp_qc_bed = ptcp_qc_bed,
      pt_linear_regression = pt_linear_regression,
      log_level = log_level,
      runtime_attributes = runtime_attributes
  }

  # Output organization
  ## Alignments
  Array[String] output_mapped_bam = ptcp.mapped_bam # !StringCoercion

  ## TRGT
  Array[String] output_trgt_vcf = ptcp.trgt_vcf # !StringCoercion
  Array[String] output_trgt_spanning_bam = ptcp.trgt_spanning_bam # !StringCoercion
  Array[String] output_images_motifs_allele = ptcp.images_motifs_allele # !StringCoercion
  Array[String] output_images_meth_allele = ptcp.images_meth_allele # !StringCoercion
  Array[String] output_images_motifs_waterfall = ptcp.images_motifs_waterfall # !StringCoercion
  Array[String] output_images_meth_waterfall = ptcp.images_meth_waterfall # !StringCoercion
  Array[String] output_reads_overlapping_repeats = ptcp.reads_overlapping_repeats # !StringCoercion

  ## Paraphase
  Array[String] output_paraphase_bam = ptcp.paraphase_bam # !StringCoercion
  Array[String] output_paraphase_json = ptcp.paraphase_json # !StringCoercion
  Array[String] output_havanno_json = select_all(ptcp.havanno_json) # !StringCoercion
  Array[String] output_f8_vcf = ptcp.f8_vcf # !StringCoercion
  Array[String] output_f8_json = ptcp.f8_json # !StringCoercion

  ## Sawfish
  Array[String] output_sawfish_vcf = ptcp.sawfish_vcf # !StringCoercion
  Array[String] output_sawfish_minimap2_bam = ptcp.sawfish_minimap2_bam # !StringCoercion

  ## QC reports
  Array[String] output_ptcp_qc_reports = ptcp.ptcp_qc_reports # !StringCoercion
  Array[String] output_ptcp_qc_csv_reports = ptcp.ptcp_qc_csv_reports # !StringCoercion

  Map[String, Array[String]] workflow_data_outputs_pre_upload = {
    "mapped_bam": output_mapped_bam,
    "trgt_vcf": output_trgt_vcf,
    "trgt_spanning_bam": output_trgt_spanning_bam,
    "images_motifs_allele": output_images_motifs_allele,
    "images_meth_allele": output_images_meth_allele,
    "images_motifs_waterfall": output_images_motifs_waterfall,
    "images_meth_waterfall": output_images_meth_waterfall,
    "reads_overlapping_repeats": output_reads_overlapping_repeats,
    "paraphase_bam": output_paraphase_bam,
    "paraphase_json": output_paraphase_json,
    "havanno_json": output_havanno_json,
    "f8_vcf": output_f8_vcf,
    "f8_json": output_f8_json,
    "sawfish_vcf": output_sawfish_vcf,
    "sawfish_minimap2_bam": output_sawfish_minimap2_bam,
    "ptcp_qc_reports": output_ptcp_qc_reports,
    "ptcp_qc_csv_reports": output_ptcp_qc_csv_reports
  }

  # We use the same output names as above but target the _index files, so that the indices are written alongside the VCFs
  Array[String] output_mapped_bam_bai = ptcp.mapped_bam_bai # !StringCoercion
  Array[String] output_trgt_spanning_bam_bai = ptcp.trgt_spanning_bam_bai # !StringCoercion
  Array[String] output_reads_overlapping_repeats_bai = ptcp.reads_overlapping_repeats_bai # !StringCoercion
  Array[String] output_paraphase_bam_bai = ptcp.paraphase_bam_bai # !StringCoercion
  Array[String] output_sawfish_vcf_tbi = ptcp.sawfish_vcf_tbi # !StringCoercion
  Array[String] output_sawfish_minimap2_bam_bai = ptcp.sawfish_minimap2_bam_bai # !StringCoercion

  Map[String, Array[String]] workflow_index_outputs_pre_upload = {
    "mapped_bam": output_mapped_bam_bai,
    "trgt_spanning_bam": output_trgt_spanning_bam_bai,
    "reads_overlapping_repeats": output_reads_overlapping_repeats_bai,
    "paraphase_bam": output_paraphase_bam_bai,
    "sawfish_vcf": output_sawfish_vcf_tbi,
    "sawfish_minimap2_bam": output_sawfish_minimap2_bam_bai
  }

  if (defined(output_bucket)) {
    call OrganizeOutputs.create_timestamp {
      input:
        runtime_attributes = runtime_attributes
    }

    call OrganizeOutputs.organize_outputs as organize_data_outputs {
      input:
        identifier = batch_id,
        workflow_outputs_pre_upload = workflow_data_outputs_pre_upload,
        timestamp = create_timestamp.timestamp,
        workflow_name = workflow_name,
        workflow_version = workflow_version,
        output_bucket = select_first([output_bucket]),
        backend = backend,
        runtime_attributes = runtime_attributes
    }

    call OrganizeOutputs.organize_outputs as organize_index_outputs {
      input:
        identifier = batch_id,
        workflow_outputs_pre_upload = workflow_index_outputs_pre_upload,
        timestamp = create_timestamp.timestamp,
        workflow_name = workflow_name,
        workflow_version = workflow_version,
        output_bucket = select_first([output_bucket]),
        backend = backend,
        runtime_attributes = runtime_attributes
    }


    Map[String, Array[String]] workflow_data_outputs_uploaded = read_json(organize_data_outputs.output_manifest_json)
    Map[String, Array[String]] workflow_index_outputs_uploaded = read_json(organize_index_outputs.output_manifest_json)
  }

  Map[String, Array[String]] data_outputs = select_first([workflow_data_outputs_uploaded, workflow_data_outputs_pre_upload])
  Map[String, Array[String]] index_outputs = select_first([workflow_index_outputs_uploaded, workflow_index_outputs_pre_upload])

  output {
    Array[String] sample_ids = ptcp.sample_names

    # Alignments
    Array[File] mapped_bam = data_outputs["mapped_bam"] # !FileCoercion
    Array[File] mapped_bam_bai = index_outputs["mapped_bam"] # !FileCoercion

    # TRGT
    Array[File] trgt_vcf = data_outputs["trgt_vcf"] # !FileCoercion
    Array[File] trgt_spanning_bam = data_outputs["trgt_spanning_bam"] # !FileCoercion
    Array[File] trgt_spanning_bam_bai = index_outputs["trgt_spanning_bam"] # !FileCoercion
    Array[File] images_motifs_allele = data_outputs["images_motifs_allele"] # !FileCoercion
    Array[File] images_meth_allele = data_outputs["images_meth_allele"] # !FileCoercion
    Array[File] images_motifs_waterfall = data_outputs["images_motifs_waterfall"] # !FileCoercion
    Array[File] images_meth_waterfall = data_outputs["images_meth_waterfall"] # !FileCoercion
    Array[File] reads_overlapping_repeats = data_outputs["reads_overlapping_repeats"] # !FileCoercion
    Array[File] reads_overlapping_repeats_bai = index_outputs["reads_overlapping_repeats"] # !FileCoercion

    Array[File] paraphase_bam = data_outputs["paraphase_bam"] # !FileCoercion
    Array[File] paraphase_bam_bai = index_outputs["paraphase_bam"] # !FileCoercion
    Array[File] paraphase_json = data_outputs["paraphase_json"] # !FileCoercion
    # Array[Array[File]] paraphase_vcfs = ???
    Array[File] havanno_json = data_outputs["havanno_json"] # !FileCoercion
    Array[File] f8_vcf = data_outputs["f8_vcf"] # !FileCoercion
    Array[File] f8_json = data_outputs["f8_json"] # !FileCoercion

    Array[File] ptcp_qc_reports = data_outputs["ptcp_qc_reports"] # !FileCoercion
    Array[File] ptcp_qc_csv_reports = data_outputs["ptcp_qc_csv_reports"] # !FileCoercion

    Array[File] sawfish_vcf = data_outputs["sawfish_vcf"] # !FileCoercion
    Array[File] sawfish_vcf_tbi = index_outputs["sawfish_vcf_tbi"] # !FileCoercion
    Array[File] sawfish_minimap2_bam = data_outputs["sawfish_minimap2_bam"] # !FileCoercion
    Array[File] sawfish_minimap2_bam_bai = index_outputs["sawfish_minimap2_bam"] # !FileCoercion
  }
}

task create_sample_sheet {
  input {
    String batch_id
    Array[Sample] samples

    RuntimeAttributes runtime_attributes
  }

  # TODO
  Int disk_size = 100
  Int threads = 2
  Int mem_gb = 4

  command <<<
    set -euo pipefail

    # TODO somthing somethign make the sample sheet
    cat "~{write_json(samples)}"

    touch "~{batch_id}.sample_sheet.csv"
    touch "~{batch_id}.hifi_reads.txt"
    touch "~{batch_id}.fail_reads.txt"
  >>>

  output {
    File sample_sheet = "~{batch_id}.sample_sheet.csv"

    Array[File] hifi_reads = read_lines("~{batch_id}.hifi_reads.txt")
    Array[File] fail_reads = read_lines("~{batch_id}.fail_reads.txt")
  }

  runtime {
    docker: "~{runtime_attributes.container_registry}/ptcp:3.2"
    cpu: threads
    memory: "~{mem_gb}  GB"
    disk: disk_size + " GB"
    disks: "local-disk " + disk_size + " SSD"
    preemptible: runtime_attributes.preemptible_tries
    maxRetries: runtime_attributes.max_retries
    awsBatchRetryAttempts: runtime_attributes.max_retries  # !UnknownRuntimeKey
    zones: runtime_attributes.zones
    cpuPlatform: runtime_attributes.cpu_platform
  }
}