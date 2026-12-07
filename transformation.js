(context) => {
  // ewes attaches each sample's custom attributes from sample-service as
  // sample.attributes, e.g. { "sequencing_run": { "id": "..." } }
  const getSequencingRunId = (sample) => {
    return sample.attributes?.sequencing_run?.id;
  };

  // Every sample in the batch must name the same sequencing run
  const getBatchId = () => {
    const missing = context.samples
      .filter(sample => !getSequencingRunId(sample))
      .map(sample => sample.id);
    if (missing.length > 0) {
      throw new Error(`Custom attribute sequencing_run.id is not set for: ${missing.join(', ')}`);
    }

    const runIds = [...new Set(context.samples.map(getSequencingRunId))];
    if (runIds.length > 1) {
      throw new Error(`Samples come from more than one sequencing run (${runIds.sort().join(', ')}); submit one batch per run`);
    }

    return runIds[0];
  };

  // TODO: fail reads are not part of the sample context yet, so they are
  // inferred from each HiFi reads path rather than supplied directly.
  // PacBio writes fail reads to a fail_reads directory beside hifi_reads, with
  // the same movie and barcode: <run>/hifi_reads/<movie>.hifi_reads.<bc>.bam ->
  // <run>/fail_reads/<movie>.fail_reads.<bc>.bam
  const getFailReadsPath = (hifiReadsPath) => {
    const lastSlash = hifiReadsPath.lastIndexOf('/');
    const hifiDir = hifiReadsPath.slice(0, lastSlash);
    const hifiBasename = hifiReadsPath.slice(lastSlash + 1);

    const parentDir = hifiDir.slice(0, hifiDir.lastIndexOf('/'));
    const failBasename = hifiBasename.replace('.hifi_reads.', '.fail_reads.');

    if (failBasename === hifiBasename) {
      throw new Error(`Cannot derive fail reads path; expected '.hifi_reads.' in file name: ${hifiReadsPath}`);
    }

    return parentDir + '/fail_reads/' + failBasename;
  };

  // The PTCP tasks accept only "M" or "F"
  const PTCP_SEX = { MALE: 'M', FEMALE: 'F' };

  if (!context.samples) {
    throw new Error('Samples are required for this transformation');
  }
  if (context.workflow_params['ptcp_wrapper.samples']?.length > 0) {
    return {};
  }

  const samplesWithoutSex = context.samples
    .filter(sample => !Object.hasOwn(PTCP_SEX, sample.sex ?? ''))
    .map(sample => `${sample.id} (sex: ${sample.sex ?? 'not set'})`);
  if (samplesWithoutSex.length > 0) {
    throw new Error(`Sex must be MALE or FEMALE for every sample; not set for: ${samplesWithoutSex.join(', ')}`);
  }

  const backend = context.workflow_params['ptcp_wrapper.backend'];

  return {
    workflow_params: {
      'ptcp_wrapper.batch_id': context.workflow_params['ptcp_wrapper.batch_id'] ?? getBatchId(),
      'ptcp_wrapper.samples': context.samples.map(sample => {
        const hifiReads = sample.files
          .map(sampleFile => sampleFile.path)
          .filter(path => path.endsWith('.bam'));

        if (hifiReads.length === 0) {
          throw new Error(`Sample ${sample.id} has no HiFi reads BAM files`);
        }

        return {
          sample_id: sample.id,
          hifi_reads: hifiReads,
          fail_reads: hifiReads.map(getFailReadsPath),
          sex: PTCP_SEX[sample.sex]
        };
      }),
    },
    workflow_engine_parameters: backend === 'AWS-HealthOmics' ? { ...context.workflow_engine_parameters, storage_type: 'DYNAMIC' } : context.workflow_engine_parameters
  };
}
